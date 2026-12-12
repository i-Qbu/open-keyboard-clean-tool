import XCTest
@testable import OpenKeyboardCleanTool

final class UnlockMonitorTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 0)

    func testCommandKeysMatchTheHardwareCodesAndDeviceFlags() {
        XCTAssertEqual(UnlockMonitor.leftCommandKeyCode, 55)
        XCTAssertEqual(UnlockMonitor.rightCommandKeyCode, 54)
        XCTAssertEqual(UnlockMonitor.leftCommandFlag, 0x0000_0008)
        XCTAssertEqual(UnlockMonitor.rightCommandFlag, 0x0000_0010)
        XCTAssertEqual(UnlockMonitor.duration, 10)
    }

    func testHoldCompletesOnlyAfterTenContinuousSeconds() {
        var monitor = primedMonitor(at: start)

        XCTAssertEqual(monitor.holdProgress(at: start), 0)
        XCTAssertEqual(
            monitor.holdProgress(at: start.addingTimeInterval(4)) ?? -1,
            0.4,
            accuracy: 0.000_1
        )
        XCTAssertFalse(monitor.consumeCompletion(at: start.addingTimeInterval(9.999)))
        XCTAssertTrue(monitor.consumeCompletion(at: start.addingTimeInterval(10)))
        XCTAssertFalse(monitor.consumeCompletion(at: start.addingTimeInterval(11)))
        XCTAssertNil(monitor.holdProgress(at: start.addingTimeInterval(11)))
    }

    func testReleasingTheButtonResetsTheCount() {
        var monitor = primedMonitor(at: start)
        let releasedAt = start.addingTimeInterval(6)
        monitor.noteLeftButton(isDown: false, at: releasedAt)

        XCTAssertNil(monitor.holdProgress(at: releasedAt))
        XCTAssertFalse(monitor.consumeCompletion(at: start.addingTimeInterval(20)))

        let again = start.addingTimeInterval(7)
        monitor.noteLeftButton(isDown: true, at: again)
        XCTAssertEqual(monitor.holdProgress(at: again), 0)
        XCTAssertFalse(monitor.consumeCompletion(at: again.addingTimeInterval(9.999)))
        XCTAssertTrue(monitor.consumeCompletion(at: again.addingTimeInterval(10)))
    }

    func testReleasingEitherCommandResetsTheCount() {
        var releasedLeft = primedMonitor(at: start)
        releasedLeft.noteFlagsChanged(
            keyCode: UnlockMonitor.leftCommandKeyCode,
            rawFlags: UnlockMonitor.rightCommandFlag | UnlockMonitor.commandFlag,
            at: start.addingTimeInterval(4)
        )
        XCTAssertFalse(releasedLeft.leftCommandHeld)
        XCTAssertTrue(releasedLeft.rightCommandHeld)
        XCTAssertNil(releasedLeft.holdProgress(at: start.addingTimeInterval(4)))
        XCTAssertFalse(releasedLeft.consumeCompletion(at: start.addingTimeInterval(30)))

        var releasedRight = primedMonitor(at: start)
        releasedRight.noteFlagsChanged(
            keyCode: UnlockMonitor.rightCommandKeyCode,
            rawFlags: UnlockMonitor.leftCommandFlag | UnlockMonitor.commandFlag,
            at: start.addingTimeInterval(4)
        )
        XCTAssertTrue(releasedRight.leftCommandHeld)
        XCTAssertFalse(releasedRight.rightCommandHeld)
        XCTAssertNil(releasedRight.holdProgress(at: start.addingTimeInterval(4)))
    }

    func testOneKeyOrAClickCannotUnlock() {
        let later = start.addingTimeInterval(30)

        var leftOnly = UnlockMonitor()
        leftOnly.noteFlagsChanged(
            keyCode: UnlockMonitor.leftCommandKeyCode,
            rawFlags: UnlockMonitor.leftCommandFlag | UnlockMonitor.commandFlag,
            at: start
        )
        leftOnly.noteLeftButton(isDown: true, at: start)
        XCTAssertFalse(leftOnly.consumeCompletion(at: later))
        XCTAssertNil(leftOnly.holdProgress(at: later))

        var rightOnly = UnlockMonitor()
        rightOnly.noteFlagsChanged(
            keyCode: UnlockMonitor.rightCommandKeyCode,
            rawFlags: UnlockMonitor.rightCommandFlag | UnlockMonitor.commandFlag,
            at: start
        )
        rightOnly.noteLeftButton(isDown: true, at: start)
        XCTAssertFalse(rightOnly.consumeCompletion(at: later))

        var buttonOnly = UnlockMonitor()
        buttonOnly.noteLeftButton(isDown: true, at: start)
        XCTAssertFalse(buttonOnly.consumeCompletion(at: later))

        var commandsOnly = UnlockMonitor()
        commandsOnly.noteAbsoluteDeviceFlags(
            rawFlags: UnlockMonitor.leftCommandFlag | UnlockMonitor.rightCommandFlag,
            at: start
        )
        XCTAssertFalse(commandsOnly.consumeCompletion(at: later))
    }

    func testOtherModifiersDoNotResetTheHoldWhileCommandStaysDown() {
        var monitor = primedMonitor(at: start)
        monitor.noteFlagsChanged(
            keyCode: 56,
            rawFlags: bothCommandFlags | 0x0002_0000,
            at: start.addingTimeInterval(3)
        )
        XCTAssertTrue(monitor.consumeCompletion(at: start.addingTimeInterval(10)))
    }

    func testAModifierEventWithNoCommandFlagClearsTheHold() {
        var monitor = primedMonitor(at: start)
        monitor.noteFlagsChanged(keyCode: 56, rawFlags: 0, at: start.addingTimeInterval(3))
        XCTAssertFalse(monitor.leftCommandHeld)
        XCTAssertFalse(monitor.rightCommandHeld)
        XCTAssertNil(monitor.holdProgress(at: start.addingTimeInterval(3)))
    }

    func testKeycodesStillCountWhenDeviceBitsAreMissing() {
        var monitor = UnlockMonitor()
        let commandOnly = UnlockMonitor.commandFlag
        monitor.noteFlagsChanged(keyCode: UnlockMonitor.leftCommandKeyCode, rawFlags: commandOnly, at: start)
        monitor.noteFlagsChanged(keyCode: UnlockMonitor.rightCommandKeyCode, rawFlags: commandOnly, at: start)
        monitor.noteLeftButton(isDown: true, at: start)

        XCTAssertTrue(monitor.leftCommandHeld)
        XCTAssertTrue(monitor.rightCommandHeld)
        XCTAssertEqual(monitor.holdProgress(at: start), 0)

        // Right Command is still down, so the device-independent flag stays set.
        monitor.noteFlagsChanged(
            keyCode: UnlockMonitor.leftCommandKeyCode,
            rawFlags: commandOnly,
            at: start.addingTimeInterval(4)
        )
        XCTAssertFalse(monitor.leftCommandHeld)
        XCTAssertTrue(monitor.rightCommandHeld)
        XCTAssertNil(monitor.holdProgress(at: start.addingTimeInterval(4)))
        XCTAssertFalse(monitor.consumeCompletion(at: start.addingTimeInterval(30)))
    }

    func testACommandEventThatCarriesBothDeviceBitsRecoversAMissedPress() {
        var monitor = UnlockMonitor()
        monitor.noteFlagsChanged(
            keyCode: UnlockMonitor.rightCommandKeyCode,
            rawFlags: bothCommandFlags,
            at: start
        )
        XCTAssertTrue(monitor.leftCommandHeld)
        XCTAssertTrue(monitor.rightCommandHeld)
        XCTAssertNil(monitor.holdProgress(at: start))
    }

    private var bothCommandFlags: UInt64 {
        UnlockMonitor.leftCommandFlag | UnlockMonitor.rightCommandFlag | UnlockMonitor.commandFlag
    }

    private func primedMonitor(at time: Date) -> UnlockMonitor {
        var monitor = UnlockMonitor()
        monitor.noteFlagsChanged(
            keyCode: UnlockMonitor.leftCommandKeyCode,
            rawFlags: UnlockMonitor.leftCommandFlag | UnlockMonitor.commandFlag,
            at: time
        )
        monitor.noteFlagsChanged(
            keyCode: UnlockMonitor.rightCommandKeyCode,
            rawFlags: bothCommandFlags,
            at: time
        )
        monitor.noteLeftButton(isDown: true, at: time)
        return monitor
    }
}

final class CleaningPreferencesTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "OpenKeyboardCleanToolTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testAutoUnlockIsOffByDefault() {
        let preferences = CleaningPreferences.load(from: defaults)
        XCTAssertFalse(preferences.autoUnlockEnabled)
        XCTAssertNil(preferences.autoUnlockInterval)
        XCTAssertTrue(preferences.quitAfterCleaning)
        XCTAssertEqual(preferences.autoUnlockMinutes, CleaningPreferences.defaultAutoUnlockMinutes)
    }

    func testAutoUnlockIntervalUsesTheStoredMinutes() {
        defaults.set(true, forKey: CleaningPreferences.Key.autoUnlockEnabled)
        defaults.set(2, forKey: CleaningPreferences.Key.autoUnlockMinutes)

        let preferences = CleaningPreferences.load(from: defaults)
        XCTAssertEqual(preferences.autoUnlockInterval, 120)
    }

    func testAutoUnlockMinutesAreClamped() {
        defaults.set(true, forKey: CleaningPreferences.Key.autoUnlockEnabled)
        defaults.set(0, forKey: CleaningPreferences.Key.autoUnlockMinutes)
        XCTAssertEqual(CleaningPreferences.load(from: defaults).autoUnlockMinutes, 1)
        XCTAssertEqual(CleaningPreferences.load(from: defaults).autoUnlockInterval, 60)

        defaults.set(500, forKey: CleaningPreferences.Key.autoUnlockMinutes)
        XCTAssertEqual(CleaningPreferences.load(from: defaults).autoUnlockMinutes, 60)
    }

    func testQuitAfterCleaningCanBeTurnedOff() {
        defaults.set(false, forKey: CleaningPreferences.Key.quitAfterCleaning)
        XCTAssertFalse(CleaningPreferences.load(from: defaults).quitAfterCleaning)
    }

    func testAutoUnlockScheduleCountsDownOnTheWallClock() {
        let started = Date(timeIntervalSince1970: 1_000)
        let schedule = AutoUnlockSchedule(startedAt: started, duration: 60)
        XCTAssertEqual(schedule.secondsRemaining(at: started), 60)
        XCTAssertEqual(schedule.secondsRemaining(at: started.addingTimeInterval(0.1)), 60)
        XCTAssertEqual(schedule.secondsRemaining(at: started.addingTimeInterval(59.2)), 1)
        XCTAssertFalse(schedule.isDue(at: started.addingTimeInterval(59.9)))
        XCTAssertTrue(schedule.isDue(at: started.addingTimeInterval(60)))
        XCTAssertEqual(schedule.secondsRemaining(at: started.addingTimeInterval(60)), 0)
    }
}
