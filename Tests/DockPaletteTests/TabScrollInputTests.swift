import AppKit
import XCTest
import DockPaletteCore
@testable import DockPalette

final class TabScrollInputTests: XCTestCase {
    func testNativeWheelEventConversionAndExactModifierMatchingWithoutPostingEvents() throws {
        // Construct only; never post to the OS or interact with the user's apps/settings.
        let raw = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                        wheel1: -1, wheel2: 0, wheel3: 0))
        raw.flags = .maskControl
        let event = try XCTUnwrap(NSEvent(cgEvent: raw))
        var tracker = PaletteTabScroll()
        XCTAssertEqual(PaletteTabScrollInput.receive(event, configuration: .init(), tracker: &tracker), .switchTab(1))
        raw.flags = [.maskControl, .maskAlternate]
        let other = try XCTUnwrap(NSEvent(cgEvent: raw))
        XCTAssertEqual(PaletteTabScrollInput.receive(other, configuration: .init(), tracker: &tracker), .passThrough)
        var custom = PaletteTabSwitching()
        custom.scrollModifiers = [.control, .option]
        XCTAssertEqual(PaletteTabScrollInput.receive(other, configuration: custom, tracker: &tracker), .switchTab(1))
        custom.scrollEnabled = false
        XCTAssertEqual(PaletteTabScrollInput.receive(other, configuration: custom, tracker: &tracker), .passThrough)

        var plain = PaletteTabSwitching()
        plain.scrollWithoutModifiers = true
        plain.scrollModifiers = []
        raw.flags = []
        let unmodified = try XCTUnwrap(NSEvent(cgEvent: raw))
        tracker.reset()
        XCTAssertEqual(PaletteTabScrollInput.receive(unmodified, configuration: plain, tracker: &tracker), .switchTab(1))
        XCTAssertEqual(PaletteTabScrollInput.receive(unmodified, configuration: .init(), tracker: &tracker), .passThrough)
        let sideways = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 0, wheel2: -1, wheel3: 0))
        tracker.reset()
        XCTAssertEqual(PaletteTabScrollInput.receive(try XCTUnwrap(NSEvent(cgEvent: sideways)), configuration: plain, tracker: &tracker),
                       .passThrough, "Horizontal wheels keep paging")
    }

    func testModifierConversionIgnoresCapsLockAndDeviceFlags() {
        XCTAssertEqual(InputModifiers.read(NSEvent.ModifierFlags([.control, .capsLock, .numericPad, .function])), [.control])
        XCTAssertEqual(InputModifiers.read(NSEvent.ModifierFlags([.command, .shift])), [.command, .shift])
    }
}
