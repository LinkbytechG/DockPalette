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

    func testPlainScrollingIsAnExplicitChoiceAndOlderFilesKeepTheirChord() throws {
        var switching = PaletteTabSwitching()
        XCTAssertFalse(switching.scrollWithoutModifiers)
        XCTAssertTrue(switching.reservesScroll)
        switching.scrollWithoutModifiers = true
        switching.scrollModifiers = []
        XCTAssertTrue(switching.matches([]))
        XCTAssertFalse(switching.matches([.control]), "A held key leaves the scroll to other uses, such as Shift for horizontal")
        XCTAssertFalse(switching.reservesScroll, "Plain scrolling must share the wheel with paging")
        switching.scrollEnabled = false
        XCTAssertFalse(switching.matches([]))
        switching.scrollEnabled = true
        XCTAssertEqual(try JSONDecoder().decode(PaletteTabSwitching.self, from: JSONEncoder().encode(switching)), switching)

        let older = try JSONDecoder().decode(PaletteTabSwitching.self, from: Data(#"{"scrollEnabled":true,"scrollModifiers":[]}"#.utf8))
        XCTAssertFalse(older.matches([]), "An older empty chord still means no takeover")
        let broken = try JSONDecoder().decode(PaletteTabSwitching.self,
                                              from: Data(#"{"scrollModifiers":["Option"],"scrollWithoutModifiers":"yes"}"#.utf8))
        XCTAssertFalse(broken.scrollWithoutModifiers)
        XCTAssertTrue(broken.matches([.option]))
    }

    func testSharedScrollLeavesHorizontalContactsToPagingAndClaimsVerticalOnes() {
        var scroll = PaletteTabScroll()
        func receive(_ x: Double, _ y: Double, _ phase: PaletteScrollPaging.Phase, at time: Double,
                     precise: Bool = true, momentum: Bool = false) -> PaletteTabScroll.Action {
            scroll.receive(x: x, y: y, precise: precise, phase: phase, momentum: momentum, matches: true, exclusive: false, timestamp: time)
        }
        // A horizontal swipe, including its begin, end and momentum, reaches the pager untouched.
        XCTAssertEqual(receive(0, 0, .began, at: 0), .passThrough)
        XCTAssertEqual(receive(4, 1, .changed, at: 0.01), .passThrough, "Undecided input is not claimed")
        XCTAssertEqual(receive(30, -3, .changed, at: 0.02), .passThrough)
        XCTAssertEqual(receive(0, -40, .changed, at: 0.03), .passThrough, "The contact stays horizontal")
        XCTAssertEqual(receive(0, 0, .ended, at: 0.04), .passThrough)
        XCTAssertEqual(receive(0, -50, .unphased, at: 0.05, momentum: true), .passThrough)

        // A vertical swipe switches once and keeps the rest of its contact.
        XCTAssertEqual(receive(0, 0, .began, at: 1), .passThrough)
        XCTAssertEqual(receive(1, -10, .changed, at: 1.01), .consumed)
        XCTAssertEqual(receive(0, -14, .changed, at: 1.02), .switchTab(1))
        XCTAssertEqual(receive(40, 0, .changed, at: 1.03), .consumed)
        XCTAssertEqual(receive(0, 0, .ended, at: 1.04), .consumed)

        // A conventional wheel: one notch switches; a tilt or Shift-wheel goes to paging.
        XCTAssertEqual(receive(0, 1, .unphased, at: 2, precise: false), .switchTab(-1))
        XCTAssertEqual(receive(0, 1, .unphased, at: 2.05, precise: false), .consumed)
        XCTAssertEqual(receive(-1, 0, .unphased, at: 3, precise: false), .passThrough)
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
