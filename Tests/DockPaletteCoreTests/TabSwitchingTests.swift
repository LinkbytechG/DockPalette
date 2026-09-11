import XCTest
@testable import DockPaletteCore

final class TabSwitchingTests: XCTestCase {
    func testLegacySettingsDefaultToControlAndKeepAllExistingValues() throws {
        var saved = PaletteConfiguration()
        saved.items = [.init(name: "A", path: "/A.app")]
        saved.columnCount = 10
        saved.iconSpacing = 3
        saved.moduleOrder = [PaletteModules.apps, PaletteModules.dock]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any])
        json.removeValue(forKey: "tabSwitching")
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored, saved)
        XCTAssertTrue(restored.tabSwitching.matches([.control]))
        XCTAssertFalse(restored.tabSwitching.matches([]))
        XCTAssertFalse(restored.tabSwitching.matches([.control, .option]))
        saved.tabSwitching.scrollModifiers = [.option, .command]
        XCTAssertTrue(saved.tabSwitching.matches([.option, .command]))
        XCTAssertEqual(try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(saved)), saved)
        saved.tabSwitching.scrollEnabled = false
        XCTAssertFalse(saved.tabSwitching.matches([.option, .command]))
        saved.tabSwitching.scrollEnabled = true
        saved.tabSwitching.scrollModifiers = []
        XCTAssertFalse(saved.tabSwitching.matches([]), "Never capture unmodified scrolling with an empty chord")
    }

    func testWheelBurstSwitchesImmediatelyOnlyOnceThenRearmsAfterQuietPeriod() {
        var scroll = PaletteTabScroll()
        XCTAssertEqual(scroll.receive(x: 0, y: -1, precise: false, phase: .unphased, matches: true, timestamp: 0), .switchTab(1))
        for step in 1...100 {
            XCTAssertEqual(scroll.receive(x: 0, y: step.isMultiple(of: 2) ? 5 : -5, precise: false,
                                           phase: .unphased, matches: true, timestamp: Double(step) * 0.02), .consumed)
        }
        XCTAssertEqual(scroll.receive(x: 0, y: 1, precise: false, phase: .unphased, matches: true, timestamp: 2.3), .switchTab(-1))
    }

    func testPreciseScrollThresholdIgnoresJitterHorizontalInputAndMomentum() {
        var scroll = PaletteTabScroll()
        XCTAssertEqual(scroll.receive(x: 0, y: 0, precise: true, phase: .began, matches: true, timestamp: 0), .consumed)
        XCTAssertEqual(scroll.receive(x: 40, y: 2, precise: true, phase: .changed, matches: true, timestamp: 0.01), .consumed)
        for step in 1...3 {
            XCTAssertEqual(scroll.receive(x: 0, y: -6, precise: true, phase: .changed, matches: true, timestamp: Double(step) * 0.02), .consumed)
        }
        XCTAssertEqual(scroll.receive(x: 0, y: -6, precise: true, phase: .changed, matches: true, timestamp: 0.1), .switchTab(1))
        XCTAssertEqual(scroll.receive(x: 0, y: -200, precise: true, phase: .changed, matches: true, timestamp: 0.2), .consumed)
        _ = scroll.receive(x: 0, y: 0, precise: true, phase: .ended, matches: true, timestamp: 0.3)
        XCTAssertEqual(scroll.receive(x: 0, y: -200, precise: true, phase: .unphased, momentum: true, matches: true, timestamp: 0.5), .consumed)
        XCTAssertEqual(scroll.receive(x: 0, y: 24, precise: true, phase: .began, matches: true, timestamp: 0.6), .switchTab(-1))
    }

    func testNonMatchingModifiersPassThroughAndCancellationClearsPartialMovement() {
        var scroll = PaletteTabScroll()
        XCTAssertEqual(scroll.receive(x: 0, y: -30, precise: true, phase: .began, matches: false, timestamp: 0), .passThrough)
        XCTAssertEqual(scroll.receive(x: 0, y: -100, precise: true, phase: .changed, matches: true, timestamp: 0.05), .consumed,
                       "Do not adopt a contact that began outside the panel or before pressing the chord")
        _ = scroll.receive(x: 0, y: -20, precise: true, phase: .began, matches: true, timestamp: 0.1)
        _ = scroll.receive(x: 0, y: 0, precise: true, phase: .cancelled, matches: true, timestamp: 0.2)
        XCTAssertEqual(scroll.receive(x: 0, y: -5, precise: true, phase: .began, matches: true, timestamp: 0.3), .consumed)
        _ = scroll.receive(x: 0, y: -5, precise: true, phase: .changed, matches: false, timestamp: 0.4)
        XCTAssertEqual(scroll.receive(x: 0, y: -19, precise: true, phase: .began, matches: true, timestamp: 0.5), .consumed)
    }

    func testSwitchingFollowsSavedOrderAndWrapsForFutureModules() {
        let order = ["apps", "notes", "dock", "dictionary"]
        XCTAssertEqual(PaletteTabSwitching.destination(current: "apps", order: order, delta: 1), "notes")
        XCTAssertEqual(PaletteTabSwitching.destination(current: "apps", order: order, delta: -1), "dictionary")
        XCTAssertEqual(PaletteTabSwitching.destination(current: "dictionary", order: order, delta: 1), "apps")
        XCTAssertNil(PaletteTabSwitching.destination(current: "missing", order: order, delta: 1))
        XCTAssertNil(PaletteTabSwitching.destination(current: "apps", order: ["apps"], delta: 1))
    }
}
