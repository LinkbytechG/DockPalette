import XCTest
@testable import DockPaletteCore

final class ActivationTests: XCTestCase {
    func testConsumedTriggerReleaseDoesNotLeakAndOtherButtonsPassThrough() {
        var capture = MouseTriggerCapture()
        XCTAssertTrue(capture.consume(button: 3, isDown: true, matchesTrigger: true))
        XCTAssertFalse(capture.consume(button: 0, isDown: true, matchesTrigger: false))
        XCTAssertFalse(capture.consume(button: 0, isDown: false, matchesTrigger: false))
        // The keyboard chord may have been released before the mouse button.
        XCTAssertTrue(capture.consume(button: 3, isDown: false, matchesTrigger: false))
        XCTAssertFalse(capture.consume(button: 3, isDown: false, matchesTrigger: false))
        XCTAssertFalse(capture.consume(button: 4, isDown: true, matchesTrigger: false))
        XCTAssertFalse(capture.consume(button: 4, isDown: false, matchesTrigger: false))
    }

    func testFreshInstallUsesOptionCommandMovementWithoutReservingSpace() {
        let config = PaletteConfiguration().activationSettings
        XCTAssertEqual(config.preset, .optionCommand)
        XCTAssertEqual(config.primary?.input.modifiers, [.option, .command])
        XCTAssertNil(config.primary?.input.code)
        XCTAssertEqual(config.primary?.mouseAction, .move)
        XCTAssertNil(config.additional)
        XCTAssertFalse(config.requiresMouseAccess)
    }

    func testLegacyGestureAndOptionalShortcutBothRemainAvailable() {
        var old = PaletteConfiguration()
        old.gestureChord = .controlOption
        old.shortcut = .commandShiftSpace
        let migrated = old.activationSettings
        XCTAssertEqual(migrated.preset, .controlOption)
        XCTAssertEqual(migrated.primary?.mouseAction, .move)
        XCTAssertEqual(migrated.additional?.input.code, 49)
        XCTAssertEqual(migrated.additional?.input.modifiers, [.command, .shift])
        XCTAssertEqual(migrated.additional?.mouseAction, ActivationMouseAction.none)
    }

    func testLegacyUnusualChordBecomesCustomWithoutChangingItsKeys() {
        var old = PaletteConfiguration()
        old.gestureChord = .controlShiftCommand
        XCTAssertEqual(old.activationSettings.preset, .custom)
        XCTAssertEqual(old.activationSettings.primary?.input.modifiers, [.control, .shift, .command])
    }

    func testLegacyShortcutOnlyAndDisabledConfigurationsStayThatWay() {
        var old = PaletteConfiguration()
        old.gestureEnabled = false
        XCTAssertFalse(old.activationSettings.enabled)
        old.shortcut = .controlOptionSpace
        XCTAssertTrue(old.activationSettings.enabled)
        XCTAssertEqual(old.activationSettings.primary?.mouseAction, ActivationMouseAction.none)
        XCTAssertEqual(old.activationSettings.primary?.input.code, 49)
        XCTAssertNil(old.activationSettings.additional)
    }

    func testKeyboardAndMouseCustomConfigurationRoundTripsWithAppOrder() throws {
        var config = PaletteConfiguration()
        config.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        var activation = ActivationConfiguration()
        activation.preset = .custom
        activation.customInput = ActivationInput(code: 40, modifiers: [.control, .option], keyLabel: "K")
        activation.additionalEnabled = true
        activation.additionalInput = ActivationInput(kind: .mouseButton, code: 4)
        for action in ActivationMouseAction.allCases {
            activation.customMouseAction = action
            config.activation = activation
            let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
            XCTAssertEqual(restored, config)
            XCTAssertEqual(restored.activationSettings.primary?.mouseAction, action)
        }
    }

    func testChangingPresetsRetainsRecordedCustomAndDeviceBindings() {
        var config = ActivationConfiguration()
        config.customInput = ActivationInput(code: 79, modifiers: [.control], keyLabel: "F18")
        config.customMouseAction = .rightClick
        config.additionalEnabled = true
        config.additionalInput = ActivationInput(kind: .mouseButton, code: 3)
        config.preset = .controlOption
        XCTAssertEqual(config.primary?.input.modifiers, [.control, .option])
        XCTAssertEqual(config.additional?.input.code, 3)
        config.preset = .custom
        XCTAssertEqual(config.primary?.input.code, 79)
        XCTAssertEqual(config.primary?.mouseAction, .rightClick)
        config.enabled = false
        XCTAssertNil(config.primary)
        XCTAssertNil(config.additional)
        XCTAssertEqual(config.customInput?.code, 79)
    }

    func testKeyboardSignalRequiresRecordedKeyAndExactModifiers() {
        let input = ActivationInput(code: 40, modifiers: [.control, .option], keyLabel: "K")
        XCTAssertFalse(input.matches(modifiers: [.control, .option]))
        XCTAssertFalse(input.matches(modifiers: [.control], keyHeld: true))
        XCTAssertFalse(input.matches(modifiers: [.control, .option, .shift], keyHeld: true))
        XCTAssertTrue(input.matches(modifiers: [.control, .option], keyHeld: true))
        let renamed = ActivationInput(code: 40, modifiers: [.control, .option], keyLabel: "Different layout label")
        XCTAssertTrue(input.hasSameSignal(as: renamed))
    }

    func testBackAndForwardAreDistinctRecordedSignals() {
        let back = ActivationInput(kind: .mouseButton, code: 3)
        XCTAssertFalse(back.matches(modifiers: [], mouseButtons: [4]))
        XCTAssertTrue(back.matches(modifiers: [], mouseButtons: [3]))
        XCTAssertFalse(back.matches(modifiers: [.command], mouseButtons: [3]))
        XCTAssertFalse(ActivationInput(kind: .mouseButton, code: 0).isValid)
        XCTAssertFalse(ActivationInput(kind: .mouseButton, code: 500).isValid)
        XCTAssertFalse(ActivationInput().isValid)
    }

    func testNoMouseActionTriggersOncePerPressWithoutMovement() {
        var machine = ActivationStateMachine()
        XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: .none), .show)
        XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: .none), .none)
        XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: .none), .finish)
        XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: .none), .show)
        XCTAssertFalse(ActivationBinding(input: ActivationInput(code: 79), mouseAction: .none).usesHoldToOpen)
    }

    func testMovementWaitsForHeldInputAndThresholdAndFinishesOnce() {
        var machine = ActivationStateMachine()
        XCTAssertEqual(machine.update(held: false, pointer: CGPoint(x: 100, y: 0), mouseAction: .move), .none)
        XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: .move), .none)
        XCTAssertEqual(machine.update(held: true, pointer: CGPoint(x: 3, y: 4), mouseAction: .move), .none)
        XCTAssertEqual(machine.update(held: true, pointer: CGPoint(x: 12, y: 0), mouseAction: .move), .show)
        XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: .move), .finish)
        XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: .move), .none)
    }

    func testMouseClickRequiresChosenButtonAndHeldKeyboardInput() {
        for (action, correctButton) in [(ActivationMouseAction.leftClick, 0), (.rightClick, 1), (.middleClick, 2)] {
            var machine = ActivationStateMachine()
            XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: action, clickedButton: correctButton), .none)
            XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: action), .none)
            XCTAssertEqual(machine.update(held: true, pointer: CGPoint(x: 30, y: 0), mouseAction: action), .none)
            XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: action, clickedButton: (correctButton + 1) % 3), .none)
            XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: action, clickedButton: correctButton), .show)
            // Further clicks must reach the displayed launcher instead of re-triggering it.
            XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: action, clickedButton: correctButton), .none)
            XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: action), .finish)
        }
    }

    func testCancelBlocksReleaseLaunchAndRequiresFreshInputForEveryAction() {
        for action in ActivationMouseAction.allCases {
            var machine = ActivationStateMachine()
            _ = machine.update(held: true, pointer: .zero, mouseAction: action, clickedButton: action.buttonNumber)
            _ = machine.update(held: true, pointer: CGPoint(x: 20, y: 0), mouseAction: action)
            machine.cancel()
            XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: action, clickedButton: action.buttonNumber), .none)
            XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: action), .none)
            if action != .move {
                XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: action, clickedButton: action.buttonNumber), .show)
            }
        }
    }
}
