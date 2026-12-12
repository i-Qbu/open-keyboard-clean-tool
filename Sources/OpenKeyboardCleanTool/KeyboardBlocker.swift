import CoreGraphics
import Foundation

final class KeyboardBlocker {
    enum StartError: LocalizedError {
        case eventTapUnavailable

        var errorDescription: String? {
            "macOS did not allow the input event tap to start."
        }
    }

    /// Called on the main run loop with `nil` when the unlock hold is not
    /// active, and with 0...1 while it is.
    var onHoldProgress: ((Double?) -> Void)?
    /// Called on the main queue, outside the event-tap callback, after the
    /// three-way hold has lasted `UnlockMonitor.duration` seconds.
    var onHoldCompleted: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var monitor = UnlockMonitor()
    private var progressTimer: Timer?
    private var unlockNotified = false
    private var cursorDisassociated = false
    private var lockedCursor: CGPoint?
    private var isPinningCursor = false
    private var hasPublishedProgress = false
    private var publishedProgress: Double?

    var isRunning: Bool {
        guard let eventTap else { return false }
        return CGEvent.tapIsEnabled(tap: eventTap)
    }

    func start() throws {
        guard eventTap == nil else { return }

        let tap = try createTap()
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            throw StartError.eventTapUnavailable
        }

        eventTap = tap
        runLoopSource = source
        monitor = UnlockMonitor()
        unlockNotified = false
        hasPublishedProgress = false
        publishedProgress = nil
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        // Capture the point before uncoupling, then keep the cursor there.
        // Returning nil from the tap stops clicks from landing, but the
        // window server still applies HID motion unless the cursor is
        // uncoupled and, if it drifts, warped back. `stop()` reverses both.
        lockedCursor = CGEvent(source: nil)?.location
        disassociateCursor()
        seedUnlockMonitor(at: Date())
        startProgressTimer()
    }

    func stop() {
        progressTimer?.invalidate()
        progressTimer = nil
        restoreCursor()
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        eventTap = nil
        lockedCursor = nil
        monitor = UnlockMonitor()
        unlockNotified = false
        hasPublishedProgress = false
        publishedProgress = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let now = Date()
        switch UnlockObservation.observation(for: type) {
        case .flags:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            monitor.noteFlagsChanged(keyCode: keyCode, rawFlags: event.flags.rawValue, at: now)
            refreshHold(at: now)
        case .leftButton(let isDown):
            monitor.noteLeftButton(isDown: isDown, at: now)
            refreshHold(at: now)
        case .none:
            break
        }

        if Self.movesCursor(type) {
            pinCursor(event)
        }

        // nil deletes the event, so the click, drag, scroll, or gesture
        // never reaches an app. Cursor position is handled above.
        return Self.shouldBlock(type) ? nil : Unmanaged.passUnretained(event)
    }

    private static func movesCursor(_ type: CGEventType) -> Bool {
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return true
        default:
            return false
        }
    }

    static func shouldBlock(_ type: CGEventType) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            return false
        default:
            return blockedEventTypes.contains { $0.rawValue == type.rawValue }
        }
    }

    // Keyboard, pointer, scroll, and the trackpad gesture types AppKit uses
    // (NSEventType raw values). Quartz does not name the gesture types, but
    // the same numbers are delivered to a session or HID event tap.
    static let blockedEventTypes: [CGEventType] = [
        .keyDown,
        .keyUp,
        .flagsChanged,
        .leftMouseDown,
        .leftMouseUp,
        .rightMouseDown,
        .rightMouseUp,
        .mouseMoved,
        .leftMouseDragged,
        .rightMouseDragged,
        .otherMouseDown,
        .otherMouseUp,
        .otherMouseDragged,
        .scrollWheel,
        CGEventType(rawValue: 14)!, // NX_SYSDEFINED: brightness, volume, media
        CGEventType(rawValue: 18)!, // rotate
        CGEventType(rawValue: 19)!, // beginGesture
        CGEventType(rawValue: 20)!, // endGesture
        CGEventType(rawValue: 29)!, // gesture
        CGEventType(rawValue: 30)!, // magnify / pinch zoom
        CGEventType(rawValue: 31)!, // swipe
        CGEventType(rawValue: 32)!, // smartMagnify
    ]

    static let trackedEventMask: CGEventMask = blockedEventTypes.reduce(0) { mask, type in
        mask | (CGEventMask(1) << CGEventMask(type.rawValue))
    }

    // Stay on the session tap this app already uses for keys. A HID tap can
    // come back non-nil and then deliver nothing, which would silently drop
    // the keyboard lock. Cursor motion is stopped separately, because the
    // window server applies it even when this tap deletes `mouseMoved`.
    private func createTap() throws -> CFMachPort {
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.trackedEventMask,
            callback: keyboardEventCallback,
            userInfo: userInfo
        ) else {
            throw StartError.eventTapUnavailable
        }
        return tap
    }

    private func seedUnlockMonitor(at time: Date) {
        let flags = CGEventSource.flagsState(.hidSystemState).rawValue
        monitor.noteAbsoluteDeviceFlags(rawFlags: flags, at: time)
        let buttonDown = CGEventSource.buttonState(.hidSystemState, button: .left)
        monitor.noteLeftButton(isDown: buttonDown, at: time)
        refreshHold(at: time)
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.refreshHold(at: Date())
        }
        timer.tolerance = 0.02
        progressTimer = timer
        // Common modes so the 10-second hold still advances if the run loop
        // is inside a tracking mode. A perfectly still hold produces no
        // further events, so the timer is what notices completion.
        RunLoop.main.add(timer, forMode: .common)
    }

    private func refreshHold(at time: Date) {
        if monitor.consumeCompletion(at: time) {
            publishProgress(1)
            requestUnlock()
            return
        }
        publishProgress(monitor.holdProgress(at: time))
    }

    private func publishProgress(_ progress: Double?) {
        if hasPublishedProgress, publishedProgress == progress { return }
        hasPublishedProgress = true
        publishedProgress = progress
        onHoldProgress?(progress)
    }

    private func requestUnlock() {
        guard !unlockNotified else { return }
        unlockNotified = true
        progressTimer?.invalidate()
        progressTimer = nil
        // Leave the tap in place until this callback returns. Tearing it
        // down from inside the callback is not safe.
        DispatchQueue.main.async { [weak self] in
            self?.onHoldCompleted?()
        }
    }

    private func pinCursor(_ event: CGEvent) {
        guard !isPinningCursor, let lockedCursor else { return }
        let location = event.location
        // A still cursor already reports the locked point. Warping only when
        // it has drifted avoids a warp loop if the warp itself posts a move.
        if abs(location.x - lockedCursor.x) < 0.5, abs(location.y - lockedCursor.y) < 0.5 {
            return
        }
        isPinningCursor = true
        _ = CGWarpMouseCursorPosition(lockedCursor)
        isPinningCursor = false
    }

    private func disassociateCursor() {
        // `boolean_t` is the C parameter. 0 uncouples HID motion from the
        // cursor while this app is frontmost; 1 restores normal motion.
        _ = CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
        cursorDisassociated = true
    }

    private func restoreCursor() {
        guard cursorDisassociated else { return }
        _ = CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        cursorDisassociated = false
    }

    deinit {
        stop()
    }
}

private func keyboardEventCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }

    let blocker = Unmanaged<KeyboardBlocker>.fromOpaque(userInfo).takeUnretainedValue()
    return blocker.handle(type: type, event: event)
}
