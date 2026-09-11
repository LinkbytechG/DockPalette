import AppKit
import XCTest
@testable import DockPalette

final class SearchFocusTests: XCTestCase {
    @MainActor private final class Window: NSWindow {
        var simulatesKey = false
        var requests: [NSResponder] = []
        override var isKeyWindow: Bool { simulatesKey }
        override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
            if let responder { requests.append(responder) }
            return true // Never change the user's actual key window or first responder.
        }
    }

    @MainActor private func flushFocusRequests() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    @MainActor func testSearchFocusSurvivesTabDetachAndWaitsForTheActiveWindow() async {
        let window = Window(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100),
                            styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let field = PaletteSearchField.Field(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        let coordinator = PaletteSearchField.Coordinator(.init(query: "", placeholder: "Search", focusID: UUID(), onChange: { _ in }))
        window.contentView?.addSubview(field)
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertTrue(window.requests.isEmpty, "A background panel must not take keyboard focus")
        window.simulatesKey = true
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertTrue(window.requests.last === field)
        let initialCount = window.requests.count
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertEqual(window.requests.count, initialCount, "Typing must not repeatedly reset the field editor")

        field.removeFromSuperview()
        coordinator.focusID = UUID()
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertEqual(window.requests.count, initialCount)
        window.contentView?.addSubview(field)
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertEqual(window.requests.count, initialCount + 1, "Reattached tabs need a new native focus request")

        coordinator.focusID = UUID() // Command-F after clicking elsewhere inside the panel.
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertEqual(window.requests.count, initialCount + 2)

        coordinator.focusID = UUID()
        field.isHidden = true
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertEqual(window.requests.count, initialCount + 2, "A cached but hidden tab must not steal focus")
        field.isHidden = false
        coordinator.requestFocus(field)
        await flushFocusRequests()
        XCTAssertEqual(window.requests.count, initialCount + 3)
    }
}
