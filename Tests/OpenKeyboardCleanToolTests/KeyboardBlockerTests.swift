import CoreGraphics
import XCTest
@testable import OpenKeyboardCleanTool

final class KeyboardBlockerTests: XCTestCase {
    @MainActor
    func testManualLaunchDoesNotPromptOrLock() {
        var promptCount = 0
        let session = CleaningSession(
            isAccessibilityTrusted: { false },
            promptForAccessibility: { promptCount += 1 }
        )

        session.launch(autoLock: false)

        XCTAssertEqual(promptCount, 0)
        XCTAssertEqual(session.state, .idle)
    }

    @MainActor
    func testPermissionRecheckDoesNotPromptAgain() {
        var promptCount = 0
        let session = CleaningSession(
            isAccessibilityTrusted: { false },
            promptForAccessibility: { promptCount += 1 }
        )

        session.launch(autoLock: true)
        XCTAssertEqual(promptCount, 1)

        session.checkPermissionAgain()
        XCTAssertEqual(promptCount, 1)
        XCTAssertEqual(session.state, .awaitingPermission)
    }

    @MainActor
    func testFinishCanUnlockWithoutQuitting() {
        var didTerminate = false
        let session = CleaningSession(
            terminateApplication: { didTerminate = true }
        )

        session.finishCleaning(quitAfter: false)

        XCTAssertEqual(session.state, .idle)
        XCTAssertFalse(didTerminate)
    }

    @MainActor
    func testFinishQuitsWhenPreferenceIsEnabled() {
        var didTerminate = false
        let session = CleaningSession(
            terminateApplication: { didTerminate = true }
        )

        session.finishCleaning(quitAfter: true)

        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(didTerminate)
    }

    func testKeyboardEventsAreBlocked() {
        let keyboardEvents: [CGEventType] = [
            .keyDown,
            .keyUp,
            .flagsChanged,
            CGEventType(rawValue: 14)!
        ]

        for eventType in keyboardEvents {
            XCTAssertTrue(KeyboardBlocker.shouldBlock(eventType))
        }
    }

    func testPointerScrollAndGestureEventsAreBlocked() {
        let blocked: [CGEventType] = [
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
        ]

        for eventType in blocked {
            XCTAssertTrue(KeyboardBlocker.shouldBlock(eventType), "event \(eventType.rawValue)")
        }
    }

    func testGestureAndMediaTypesAreBlockedAndMasked() {
        // NX_SYSDEFINED, rotate, begin/end gesture, gesture, magnify, swipe, smart magnify.
        let rawValues: [UInt32] = [14, 18, 19, 20, 29, 30, 31, 32]
        for raw in rawValues {
            let type = CGEventType(rawValue: raw)!
            let bit = CGEventMask(1) << CGEventMask(raw)
            XCTAssertNotEqual(bit, 0)
            XCTAssertTrue(KeyboardBlocker.shouldBlock(type), "event \(raw)")
            XCTAssertEqual(KeyboardBlocker.trackedEventMask & bit, bit, "mask missing \(raw)")
        }
    }

    func testTapLifecycleEventsAreNotBlocked() {
        let allowed: [CGEventType] = [
            .null,
            .tapDisabledByTimeout,
            .tapDisabledByUserInput,
        ]

        for eventType in allowed {
            XCTAssertFalse(KeyboardBlocker.shouldBlock(eventType))
        }
    }

    func testUnlockWatchesFlagsAndTheLeftButtonOnly() {
        XCTAssertEqual(UnlockObservation.observation(for: .flagsChanged), .flags)
        XCTAssertEqual(UnlockObservation.observation(for: .leftMouseDown), .leftButton(down: true))
        XCTAssertEqual(UnlockObservation.observation(for: .leftMouseUp), .leftButton(down: false))
        XCTAssertEqual(UnlockObservation.observation(for: .rightMouseDown), .none)
        XCTAssertEqual(UnlockObservation.observation(for: .rightMouseUp), .none)
        XCTAssertEqual(UnlockObservation.observation(for: .mouseMoved), .none)
        XCTAssertEqual(UnlockObservation.observation(for: .scrollWheel), .none)
        XCTAssertEqual(UnlockObservation.observation(for: .keyDown), .none)
        XCTAssertEqual(
            UnlockObservation.observation(for: CGEventType(rawValue: 30)!),
            .none
        )
    }
}
