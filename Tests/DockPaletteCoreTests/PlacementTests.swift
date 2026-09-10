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
        config.moduleOrder = ["apps", "dock", "running"]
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
