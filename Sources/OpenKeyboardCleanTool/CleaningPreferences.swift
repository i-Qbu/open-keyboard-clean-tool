import Foundation

struct CleaningPreferences: Equatable {
    enum Key {
        static let lockOnLaunch = "lockOnLaunch"
        static let quitAfterCleaning = "quitAfterCleaning"
        static let autoUnlockEnabled = "autoUnlockEnabled"
        static let autoUnlockMinutes = "autoUnlockMinutes"
    }

    static let defaultQuitAfterCleaning = true
    static let defaultAutoUnlockMinutes = 5
    static let minimumAutoUnlockMinutes = 1
    static let maximumAutoUnlockMinutes = 60

    var quitAfterCleaning: Bool
    var autoUnlockEnabled: Bool
    var autoUnlockMinutes: Int

    /// `nil` when the safety timer is off, which is the default.
    var autoUnlockInterval: TimeInterval? {
        guard autoUnlockEnabled else { return nil }
        return TimeInterval(autoUnlockMinutes * 60)
    }

    static func load(from defaults: UserDefaults = .standard) -> CleaningPreferences {
        let quitAfterCleaning: Bool
        if defaults.object(forKey: Key.quitAfterCleaning) == nil {
            quitAfterCleaning = defaultQuitAfterCleaning
        } else {
            quitAfterCleaning = defaults.bool(forKey: Key.quitAfterCleaning)
        }

        let storedMinutes: Int
        if defaults.object(forKey: Key.autoUnlockMinutes) == nil {
            storedMinutes = defaultAutoUnlockMinutes
        } else {
            storedMinutes = defaults.integer(forKey: Key.autoUnlockMinutes)
        }

        return CleaningPreferences(
            quitAfterCleaning: quitAfterCleaning,
            autoUnlockEnabled: defaults.bool(forKey: Key.autoUnlockEnabled),
            autoUnlockMinutes: clampMinutes(storedMinutes)
        )
    }

    static func clampMinutes(_ minutes: Int) -> Int {
        min(maximumAutoUnlockMinutes, max(minimumAutoUnlockMinutes, minutes))
    }
}

struct AutoUnlockSchedule: Equatable {
    var startedAt: Date
    var duration: TimeInterval

    func isDue(at time: Date) -> Bool {
        time.timeIntervalSince(startedAt) >= duration
    }

    func secondsRemaining(at time: Date) -> Int {
        let remaining = duration - time.timeIntervalSince(startedAt)
        if remaining <= 0 { return 0 }
        return Int(remaining.rounded(.up))
    }
}
