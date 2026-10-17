import AppKit
import XCTest
import DockPaletteCore
@testable import DockPalette

/// Feeds constructed events straight to the recorder; nothing is posted to the system or other apps.
final class InputRecorderTests: XCTestCase {
    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ characters: String = "") throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                       context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                       isARepeat: false, keyCode: code))
    }

    private func modifiers(_ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                       context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 0))
    }

    @MainActor func testTypingKeysAloneAreRefusedWithAnExplanation() throws {
        let session = InputRecordingSession(allowsMouse: false, allowsModifiersOnly: true)
        for code: UInt16 in [49, 36, 48, 51, 123, 116] {
            XCTAssertTrue(session.handle(try key(code)))
            XCTAssertNil(session.candidate, "key \(code) alone would be taken from every app")
            XCTAssertNotNil(session.hint)
        }
        XCTAssertTrue(session.handle(try key(49, [.shift], " ")))
        XCTAssertNil(session.candidate, "Shift + Space still types")
        XCTAssertTrue(session.handle(try key(49, [.option], " ")))
        XCTAssertEqual(session.candidate, ActivationInput(code: 49, modifiers: [.option], keyLabel: "Space"))
        XCTAssertNil(session.hint)
        XCTAssertTrue(session.handle(try key(96)))
        XCTAssertEqual(session.candidate, ActivationInput(code: 96, keyLabel: "F5"))
    }

    @MainActor func testModifierOnlyRecordingNeedsTwoKeysAndIsPrimaryOnly() throws {
        let primary = InputRecordingSession(allowsMouse: false, allowsModifiersOnly: true)
        _ = primary.handle(try modifiers([.shift]))
        _ = primary.handle(try modifiers([]))
        XCTAssertNil(primary.candidate)
        XCTAssertNotNil(primary.hint)
        _ = primary.handle(try modifiers([.option]))
        _ = primary.handle(try modifiers([.option, .command]))
        _ = primary.handle(try modifiers([.command]))
        _ = primary.handle(try modifiers([]))
        XCTAssertEqual(primary.candidate, ActivationInput(modifiers: [.option, .command]))

        let additional = InputRecordingSession(allowsMouse: true, allowsModifiersOnly: false)
        _ = additional.handle(try modifiers([.option, .command]))
        _ = additional.handle(try modifiers([]))
        XCTAssertNil(additional.candidate, "The additional input toggles on press and would block the whole chord")
        XCTAssertNotNil(additional.hint)
    }

    @MainActor func testEscapeCancelsRecording() throws {
        let session = InputRecordingSession(allowsMouse: false, allowsModifiersOnly: true)
        var cancelled = false
        session.onCancel = { cancelled = true }
        XCTAssertTrue(session.handle(try key(53)))
        XCTAssertTrue(cancelled)
        XCTAssertNil(session.candidate)
    }
}
