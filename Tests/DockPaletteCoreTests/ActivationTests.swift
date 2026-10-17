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

    func testTypingKeysNeedARealModifierAndOnlyFunctionKeysStandAlone() {
        // Space, Return, Tab, Delete, arrows, paging keys and letters would be taken from every app.
        for code: UInt16 in [49, 36, 48, 51, 76, 117, 123, 124, 125, 126, 115, 119, 116, 121, 0, 40] {
            XCTAssertFalse(ActivationInput(code: code).isValid, "key \(code) alone")
            XCTAssertFalse(ActivationInput(code: code, modifiers: [.shift]).isValid, "Shift + key \(code)")
            XCTAssertNotNil(ActivationInput(code: code).invalidReason)
            for modifier: GestureModifier in [.command, .option, .control] {
                XCTAssertTrue(ActivationInput(code: code, modifiers: [modifier]).isValid)
            }
        }
        for code in ActivationKeys.functionKeyCodes {
            XCTAssertTrue(ActivationInput(code: code).isValid, "F-key \(code) alone")
            XCTAssertEqual(ActivationKeys.names[code]?.hasPrefix("F"), true)
        }
        XCTAssertEqual(ActivationKeys.functionKeyCodes.count, 20)
        XCTAssertFalse(ActivationInput(code: 53, modifiers: [.command]).isValid, "Escape stays reserved for cancelling")
    }

    func testModifierOnlyInputsNeedTwoModifiersAndAMouseAction() {
        for single: GestureModifier in [.shift, .command, .option, .control] {
            XCTAssertFalse(ActivationInput(modifiers: [single]).isValid)
        }
        let chord = ActivationInput(modifiers: [.option, .command])
        XCTAssertTrue(chord.isValid)
        XCTAssertTrue(chord.isModifierOnly)
        var config = ActivationConfiguration()
        config.preset = .custom
        config.customMouseAction = .none
        config.setCustomInput(chord)
        XCTAssertEqual(config.customMouseAction, .move, "Recording a chord moves off 'no mouse action'")
        XCTAssertFalse(config.customMouseActionChoices.contains(.none))
        XCTAssertNotNil(config.primary)
        // A file from an older version may still hold the combination; it stays saved but is not registered.
        config.customMouseAction = .none
        XCTAssertNil(config.primary)
        XCTAssertTrue(config.customMouseActionChoices.contains(.none), "The saved value stays selectable so the picker can show it")
        XCTAssertEqual(config.problems.count, 1)
        config.setCustomInput(ActivationInput(code: 79, keyLabel: "F18"))
        XCTAssertEqual(config.customMouseAction, .none, "Keys with no mouse action keep that choice")
        XCTAssertEqual(config.customMouseActionChoices, ActivationMouseAction.allCases)
        XCTAssertNotNil(config.primary)
        XCTAssertEqual(config.problems, [])
    }

    func testAdditionalInputRejectsModifierOnlyAndExplainsInactiveBindings() {
        var config = ActivationConfiguration()
        config.additionalEnabled = true
        config.additionalInput = ActivationInput(modifiers: [.control, .option])
        XCTAssertNil(config.additional)
        config.additionalInput = ActivationInput(code: 49, keyLabel: "Space")
        XCTAssertNil(config.additional)
        XCTAssertEqual(config.problems.count, 1)
        XCTAssertTrue(config.problems[0].contains("Space"))
        config.additionalInput = ActivationInput(code: 49, modifiers: [.option], keyLabel: "Space")
        XCTAssertNotNil(config.additional)
        config.preset = .custom
        config.customInput = ActivationInput(modifiers: [.shift])
        XCTAssertNil(config.primary)
        XCTAssertEqual(config.problems.count, 1)
        config.enabled = false
        XCTAssertEqual(config.problems, [])
    }

    func testMouseDragDuringMovementGestureCancelsUntilRelease() {
        var machine = ActivationStateMachine()
        XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: .move), .none)
        // Option-Command dragging a file in Finder: a button is held while the pointer travels.
        XCTAssertEqual(machine.update(held: true, pointer: CGPoint(x: 30, y: 0), mouseAction: .move, mouseButtonDown: true), .none)
        XCTAssertEqual(machine.update(held: true, pointer: CGPoint(x: 80, y: 0), mouseAction: .move), .none,
                       "Moving after the drop, with the keys still held, must not summon the panel")
        XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: .move), .none)
        XCTAssertEqual(machine.update(held: true, pointer: .zero, mouseAction: .move), .none)
        XCTAssertEqual(machine.update(held: true, pointer: CGPoint(x: 20, y: 0), mouseAction: .move), .show)
        // Once shown, clicking an icon while the keys are still held keeps the normal release behavior.
        XCTAssertEqual(machine.update(held: true, pointer: CGPoint(x: 20, y: 0), mouseAction: .move, mouseButtonDown: true), .none)
        XCTAssertEqual(machine.update(held: false, pointer: .zero, mouseAction: .move), .finish)
    }

    func testDecodingKeepsKnownBindingsAndDropsUnknownOnesIndividually() throws {
        let json = """
        {"enabled": true, "preset": "futurePreset", "customMouseAction": "doubleTap",
         "customInput": {"kind": "keyboard", "code": 40, "modifiers": ["Control", "Option"], "keyLabel": "K"},
         "additionalEnabled": true,
         "additionalInput": {"kind": "keyboard", "code": 40, "modifiers": ["Hyper"], "keyLabel": "K"}}
        """
        let config = try JSONDecoder().decode(ActivationConfiguration.self, from: Data(json.utf8))
        XCTAssertEqual(config.preset, .optionCommand)
        XCTAssertEqual(config.customMouseAction, .move)
        XCTAssertEqual(config.customInput, ActivationInput(code: 40, modifiers: [.control, .option], keyLabel: "K"))
        XCTAssertNil(config.additionalInput, "An unknown modifier would change the chord's meaning")
        XCTAssertTrue(config.additionalEnabled)
        let legacyInput = try JSONDecoder().decode(ActivationInput.self, from: Data(#"{"code": 79}"#.utf8))
        XCTAssertEqual(legacyInput, ActivationInput(code: 79))
    }
}
