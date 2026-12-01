import XCTest
@testable import DockPaletteCore

final class PlacementTests: XCTestCase {
    private let primary = PaletteDisplay(id: "primary-uuid", name: "Display", frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                         visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 850), isPrimary: true)
    private let lower = PaletteDisplay(id: "lower-uuid", name: "Display", frame: CGRect(x: -100, y: -1080, width: 1920, height: 1080),
                                       visibleFrame: CGRect(x: -100, y: -1055, width: 1920, height: 1030), isPrimary: false)

    func testOldConfigurationRetainsLayoutAppsAndBindingsWithPointerDefault() throws {
        var config = PaletteConfiguration()
        config.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        config.rowCount = 5
        config.columnCount = 7
        config.iconSize = 52
        config.iconSpacing = 5
        config.gestureChord = .controlOption
        config.moduleOrder = ["apps", "dock"]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
        json.removeValue(forKey: "placement")
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored, config)
        XCTAssertEqual(restored.placement.screen, .pointer)
        XCTAssertEqual(restored.placement.position, .nearPointer)
    }

    func testAllPlacementOptionsAndDisplayIdentityPersist() throws {
        for screen in PaletteScreenTarget.allCases {
            for position in PalettePosition.allCases {
                var config = PaletteConfiguration()
                config.placement.screen = screen
                config.placement.position = position
                config.placement.displayID = lower.id
                config.placement.displayName = lower.name
                let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
                XCTAssertEqual(restored, config)
            }
        }
        let unknown = try JSONDecoder().decode(PalettePlacement.self, from: Data(#"{"screen":"future","position":"future"}"#.utf8))
        XCTAssertEqual(unknown, PalettePlacement())
    }

    func testDisplaySelectionUsesPointerPrimaryAndStableIdentity() {
        let pointer = CGPoint(x: 500, y: -700)
        // Reordered, identically named screens must not change the selected identity or primary screen.
        let displays = [lower, primary]
        var placement = PalettePlacement()
        XCTAssertEqual(placement.resolvedDisplay(in: displays, pointer: pointer)?.id, lower.id)
        placement.screen = .primary
        XCTAssertEqual(placement.resolvedDisplay(in: displays, pointer: pointer)?.id, primary.id)
        placement.screen = .specified
        placement.displayID = primary.id
        XCTAssertEqual(placement.resolvedDisplay(in: displays, pointer: pointer)?.id, primary.id)
        XCTAssertEqual(placement.resolvedPosition(on: primary, pointer: pointer), .center)
        XCTAssertEqual(placement.resolvedPosition(on: lower, pointer: pointer), .nearPointer)
    }

    func testDisconnectFallsBackWithoutForgettingDisplayAndReconnectRestoresIt() {
        var placement = PalettePlacement()
        placement.screen = .specified
        placement.displayID = lower.id
        let pointer = CGPoint(x: 500, y: 500)
        XCTAssertEqual(placement.resolvedDisplay(in: [primary], pointer: pointer)?.id, primary.id)
        XCTAssertEqual(placement.displayID, lower.id)
        XCTAssertEqual(placement.resolvedDisplay(in: [primary, lower], pointer: pointer)?.id, lower.id)
        XCTAssertEqual(placement.resolvedDisplay(in: [primary], pointer: CGPoint(x: -9999, y: 9999))?.id, primary.id)
        XCTAssertNil(placement.resolvedDisplay(in: [], pointer: pointer))
    }

    func testFixedPositionsIgnorePointerAndFitVisibleAreaOnOffsetDisplays() {
        for screen in [primary.visibleFrame, lower.visibleFrame, CGRect(x: -400, y: -300, width: 400, height: 300)] {
            for position in PalettePosition.allCases {
                for (columns, rows, size) in [(7, 5, 52), (40, 20, 128)] {
                    let a = PaletteLayout.pagedPresentation(pointer: CGPoint(x: screen.minX, y: screen.minY), visibleFrame: screen,
                                                           columns: columns, rows: rows, iconSize: size, iconSpacing: 5,
                                                           showsAppNames: false, position: position)
                    let b = PaletteLayout.pagedPresentation(pointer: CGPoint(x: screen.maxX, y: screen.maxY), visibleFrame: screen,
                                                           columns: columns, rows: rows, iconSize: size, iconSpacing: 5,
                                                           showsAppNames: false, position: position)
                    XCTAssertTrue(screen.insetBy(dx: 16, dy: 16).contains(a.frame))
                    XCTAssertTrue(screen.insetBy(dx: 16, dy: 16).contains(b.frame))
                    if position != .nearPointer {
                        XCTAssertEqual(a.frame, b.frame)
                        XCTAssertEqual(a.frame.midX, screen.midX, accuracy: 0.01)
                    }
                    switch position {
                    case .center: XCTAssertEqual(a.frame.midY, screen.midY, accuracy: 0.01)
                    case .topCenter: XCTAssertEqual(a.frame.maxY, screen.maxY - 16, accuracy: 0.01)
                    case .bottomCenter: XCTAssertEqual(a.frame.minY, screen.minY + 16, accuracy: 0.01)
                    case .nearPointer: break
                    }
                }
            }
        }
    }
}

final class StatusMenuPlacementTests: XCTestCase {
    // AppKit screen coordinates: a 2270 × 950 main display with a 24-point menu bar.
    private let main = CGRect(x: 0, y: 0, width: 2270, height: 950)
    private let mainVisible = CGRect(x: 0, y: 70, width: 2270, height: 856)
    private let parked = CGRect(x: 2245, y: 926, width: 24, height: 24)

    func testClickOnTheRecordedIconKeepsTheSystemPlacement() {
        XCTAssertNil(StatusMenuPlacement.fallbackOrigin(itemFrame: parked, pointer: CGPoint(x: 2257, y: 940),
                                                        screenFrame: main, visibleFrame: mainVisible, barThickness: 24))
        XCTAssertNil(StatusMenuPlacement.fallbackOrigin(itemFrame: parked, pointer: CGPoint(x: 2244, y: 949),
                                                        screenFrame: main, visibleFrame: mainVisible, barThickness: 24),
                     "A click on the icon's edge still counts")
    }

    func testAMismatchedRecordOpensBelowTheMenuBarUnderThePointer() {
        XCTAssertEqual(StatusMenuPlacement.fallbackOrigin(itemFrame: parked, pointer: CGPoint(x: 1500, y: 940),
                                                          screenFrame: main, visibleFrame: mainVisible, barThickness: 24),
                       CGPoint(x: 1488, y: 920))
        XCTAssertEqual(StatusMenuPlacement.fallbackOrigin(itemFrame: nil, pointer: CGPoint(x: 1500, y: 940),
                                                          screenFrame: main, visibleFrame: mainVisible, barThickness: 24),
                       CGPoint(x: 1488, y: 920))
        // Another display below the main one, while the record stays on the main display.
        let below = CGRect(x: 1006, y: -790, width: 1264, height: 790)
        XCTAssertEqual(StatusMenuPlacement.fallbackOrigin(itemFrame: parked, pointer: CGPoint(x: 1700, y: -10),
                                                          screenFrame: below, visibleFrame: CGRect(x: 1006, y: -790, width: 1264, height: 766),
                                                          barThickness: 24),
                       CGPoint(x: 1688, y: -30))
    }

    func testMenuBarHeightFollowsTheNotchAndAHiddenBar() {
        let notched = CGRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertEqual(StatusMenuPlacement.fallbackOrigin(itemFrame: parked, pointer: CGPoint(x: 1300, y: 970), screenFrame: notched,
                                                          visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 945), barThickness: 24)?.y,
                       939, "The taller bar beside a camera notch")
        XCTAssertEqual(StatusMenuPlacement.fallbackOrigin(itemFrame: parked, pointer: CGPoint(x: 1500, y: 940),
                                                          screenFrame: main, visibleFrame: main, barThickness: 24)?.y,
                       920, "An automatically hidden bar reserves no space")
    }
}
