import CoreGraphics
import Foundation

/// Three-way unlock hold.
///
/// Left Command is hardware keycode 55 (`kVK_Command`) and the device-dependent
/// flag `NX_DEVICELCMDKEYMASK`. Right Command is keycode 54 (`kVK_RightCommand`)
/// and `NX_DEVICERCMDKEYMASK`. The third input is the primary mouse or trackpad
/// button. All three have to stay down together for `duration` seconds. If any
/// one is released, the start time is dropped and the next attempt starts over.
struct UnlockMonitor: Equatable {
    static let duration: TimeInterval = 10
    static let leftCommandKeyCode: Int64 = 55
    static let rightCommandKeyCode: Int64 = 54

    /// `NX_DEVICELCMDKEYMASK` from IOKit/hidsystem/IOLLEvent.h.
    static let leftCommandFlag: UInt64 = 0x0000_0008
    /// `NX_DEVICERCMDKEYMASK` from IOKit/hidsystem/IOLLEvent.h.
    static let rightCommandFlag: UInt64 = 0x0000_0010
    /// `NX_COMMANDMASK`, the device-independent Command bit.
    static let commandFlag: UInt64 = 0x0010_0000

    private(set) var leftCommandHeld = false
    private(set) var rightCommandHeld = false
    private(set) var pointerButtonHeld = false
    private var holdStartedAt: Date?

    /// `nil` when the three inputs are not all held. Otherwise 0 at the
    /// moment the hold starts, up to 1 at `duration`.
    func holdProgress(at time: Date) -> Double? {
        guard let holdStartedAt, isPrimed else { return nil }
        let elapsed = time.timeIntervalSince(holdStartedAt)
        if elapsed <= 0 { return 0 }
        return min(1, elapsed / Self.duration)
    }

    /// Seeds both Command keys from a flags word that already describes the
    /// hardware, such as `CGEventSource.flagsState`.
    mutating func noteAbsoluteDeviceFlags(rawFlags: UInt64, at time: Date) {
        leftCommandHeld = rawFlags & Self.leftCommandFlag != 0
        rightCommandHeld = rawFlags & Self.rightCommandFlag != 0
        reconcile(at: time)
    }

    /// Updates Command state from a `flagsChanged` event.
    ///
    /// `NX_DEVICELCMDKEYMASK` and `NX_DEVICERCMDKEYMASK` are the live state of
    /// each Command key when the event carries them. The keycode (55 left,
    /// 54 right) selects which side this event may release, so a one-sided
    /// flags word cannot clear the key that did not change. If neither device
    /// bit is present, that keycode is treated as a press, then a release.
    /// A non-command modifier refreshes both sides when it still carries
    /// Command device bits, and clears them when the device-independent
    /// Command flag is off.
    mutating func noteFlagsChanged(keyCode: Int64, rawFlags: UInt64, at time: Date) {
        let leftBit = rawFlags & Self.leftCommandFlag != 0
        let rightBit = rawFlags & Self.rightCommandFlag != 0
        let commandDown = rawFlags & Self.commandFlag != 0

        // No Command key is down, and the event does not name one via a
        // device bit. Drop both sides so a stuck flag cannot keep the hold.
        if !commandDown && !leftBit && !rightBit {
            leftCommandHeld = false
            rightCommandHeld = false
            reconcile(at: time)
            return
        }

        switch keyCode {
        case Self.leftCommandKeyCode:
            apply(
                bit: leftBit,
                otherBit: rightBit,
                held: &leftCommandHeld,
                otherHeld: &rightCommandHeld
            )
        case Self.rightCommandKeyCode:
            apply(
                bit: rightBit,
                otherBit: leftBit,
                held: &rightCommandHeld,
                otherHeld: &leftCommandHeld
            )
        default:
            if leftBit || rightBit {
                leftCommandHeld = leftBit
                rightCommandHeld = rightBit
            }
        }
        reconcile(at: time)
    }

    /// Prefer the device-dependent bit when this event carries either Command
    /// side. When it carries neither, the keycode is the side that changed:
    /// the first such event presses that side, and the next one releases it.
    private func apply(
        bit: Bool,
        otherBit: Bool,
        held: inout Bool,
        otherHeld: inout Bool
    ) {
        if bit || otherBit {
            held = bit
            if otherBit {
                otherHeld = true
            }
        } else if held {
            held = false
        } else {
            held = true
        }
    }

    mutating func noteLeftButton(isDown: Bool, at time: Date) {
        pointerButtonHeld = isDown
        reconcile(at: time)
    }

    /// Returns true once, after the primed hold has lasted `duration`, and
    /// clears the monitor so the same hold cannot complete again.
    mutating func consumeCompletion(at time: Date) -> Bool {
        guard let holdStartedAt, isPrimed else { return false }
        guard time.timeIntervalSince(holdStartedAt) >= Self.duration else { return false }
        self = UnlockMonitor()
        return true
    }

    private var isPrimed: Bool {
        leftCommandHeld && rightCommandHeld && pointerButtonHeld
    }

    private mutating func reconcile(at time: Date) {
        if isPrimed {
            if holdStartedAt == nil {
                holdStartedAt = time
            }
        } else {
            holdStartedAt = nil
        }
    }
}

enum UnlockObservation: Equatable {
    case flags
    case leftButton(down: Bool)
    case none

    /// Command keys arrive as `flagsChanged`. The primary button arrives as
    /// left mouse down and up. Right clicks, drags, and movement stay blocked
    /// but do not count toward the hold.
    static func observation(for type: CGEventType) -> UnlockObservation {
        switch type {
        case .flagsChanged:
            return .flags
        case .leftMouseDown:
            return .leftButton(down: true)
        case .leftMouseUp:
            return .leftButton(down: false)
        default:
            return .none
        }
    }
}
