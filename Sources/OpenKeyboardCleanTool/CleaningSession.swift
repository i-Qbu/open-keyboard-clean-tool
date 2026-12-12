import AppKit
import ApplicationServices

@MainActor
final class CleaningSession: ObservableObject {
    enum State: Equatable {
        case idle
        case checkingPermission
        case awaitingPermission
        case locked
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// `nil` when the unlock hold is not in progress. Otherwise 0...1.
    @Published private(set) var unlockHoldProgress: Double?
    /// Seconds left on the optional safety timer. `nil` when that timer is off.
    @Published private(set) var autoUnlockSecondsRemaining: Int?

    private let blocker = KeyboardBlocker()
    private let isAccessibilityTrusted: () -> Bool
    private let promptForAccessibility: () -> Void
    private let terminateApplication: @MainActor () -> Void
    private let loadPreferences: () -> CleaningPreferences
    private var terminationObserver: NSObjectProtocol?
    private var autoUnlockTimer: Timer?
    private var autoUnlockSchedule: AutoUnlockSchedule?
    private var lockGeneration = 0

    init(
        isAccessibilityTrusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        promptForAccessibility: @escaping () -> Void = {
            let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        },
        terminateApplication: @escaping @MainActor () -> Void = {
            NSApplication.shared.terminate(nil)
        },
        loadPreferences: @escaping () -> CleaningPreferences = { .load() }
    ) {
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.promptForAccessibility = promptForAccessibility
        self.terminateApplication = terminateApplication
        self.loadPreferences = loadPreferences
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tearDownLock()
            }
        }
    }

    func launch(autoLock: Bool) {
        guard autoLock, state == .idle else { return }
        startCleaning()
    }

    func startCleaning() {
        guard state != .locked else { return }

        if isAccessibilityTrusted() {
            lockKeyboard()
        } else {
            state = .awaitingPermission
            promptForAccessibility()
        }
    }

    func checkPermissionAgain() {
        state = .checkingPermission
        if isAccessibilityTrusted() {
            lockKeyboard()
        } else {
            state = .awaitingPermission
        }
    }

    func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func finishCleaning(quitAfter: Bool) {
        tearDownLock()
        unlockHoldProgress = nil
        state = .idle
        setQuitMenuEnabled(true)
        if quitAfter {
            terminateApplication()
        }
    }

    func finishAndQuit() {
        finishCleaning(quitAfter: true)
    }

    private func lockKeyboard() {
        // A failed or system-disabled tap must never poison a later retry.
        blocker.stop()
        cancelAutoUnlock()
        unlockHoldProgress = nil
        lockGeneration += 1
        bindBlockerCallbacks()

        do {
            try blocker.start()
            guard blocker.isRunning else {
                blocker.stop()
                state = .failed("The input blocker did not become active.")
                return
            }
            state = .locked
            // Quit is a click, and Command-Q is a key. Neither may end the lock.
            // Staying frontmost is also what makes cursor uncoupling apply.
            setQuitMenuEnabled(false)
            NSApplication.shared.activate(ignoringOtherApps: true)
            armAutoUnlock()
        } catch {
            blocker.stop()
            state = .failed(error.localizedDescription)
        }
    }

    private func bindBlockerCallbacks() {
        let generation = lockGeneration
        blocker.onHoldProgress = { [weak self] progress in
            Task { @MainActor in
                guard let self, self.lockGeneration == generation, self.state == .locked else { return }
                self.unlockHoldProgress = progress
            }
        }
        blocker.onHoldCompleted = { [weak self] in
            Task { @MainActor in
                guard let self, self.lockGeneration == generation else { return }
                self.completeUnlock()
            }
        }
    }

    private func completeUnlock() {
        guard state == .locked else { return }
        finishCleaning(quitAfter: loadPreferences().quitAfterCleaning)
    }

    private func armAutoUnlock() {
        cancelAutoUnlock()
        guard let duration = loadPreferences().autoUnlockInterval else { return }
        let schedule = AutoUnlockSchedule(startedAt: Date(), duration: duration)
        autoUnlockSchedule = schedule
        autoUnlockSecondsRemaining = schedule.secondsRemaining(at: Date())
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickAutoUnlock()
            }
        }
        autoUnlockTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func tickAutoUnlock() {
        guard state == .locked, let schedule = autoUnlockSchedule else { return }
        let now = Date()
        autoUnlockSecondsRemaining = schedule.secondsRemaining(at: now)
        if schedule.isDue(at: now) {
            completeUnlock()
        }
    }

    private func cancelAutoUnlock() {
        autoUnlockTimer?.invalidate()
        autoUnlockTimer = nil
        autoUnlockSchedule = nil
        autoUnlockSecondsRemaining = nil
    }

    private func tearDownLock() {
        cancelAutoUnlock()
        blocker.stop()
    }

    private func setQuitMenuEnabled(_ enabled: Bool) {
        // `NSApp` is nil until the real app starts, so unit tests never
        // create a shared application just to reach this menu.
        guard let application = NSApp else { return }
        guard let mainMenu = application.mainMenu else { return }
        for item in mainMenu.items {
            guard let submenu = item.submenu else { continue }
            for subitem in submenu.items where subitem.action == #selector(NSApplication.terminate(_:)) {
                subitem.isEnabled = enabled
            }
        }
    }

    deinit {
        if let terminationObserver {
            NotificationCenter.default.removeObserver(terminationObserver)
        }
        autoUnlockTimer?.invalidate()
        blocker.stop()
    }
}
