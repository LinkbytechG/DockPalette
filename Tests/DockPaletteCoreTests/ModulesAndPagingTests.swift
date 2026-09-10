import Foundation
import CoreGraphics
import SQLite3
import XCTest
@testable import DockPaletteCore

final class ModulesAndPagingTests: XCTestCase {
    func testModuleOrderRemovesDuplicatesAndKeepsFutureModules() {
        let order = PaletteModules.normalizedOrder(["apps", "notes", "apps", "", "dock"])
        XCTAssertEqual(order, ["apps", "notes", "dock", "running"])
        XCTAssertEqual(PaletteModules.ordered(order).map(\.id), ["apps", "dock", "running"])
        XCTAssertEqual(PaletteModules.ordered([]).first?.id, "dock")
    }

    func testOldConfigurationUpgradesWithoutChangingListOrActivation() throws {
        var old = PaletteConfiguration()
        old.items = [LauncherItem(name: "B", path: "/Apps/B.app"), LauncherItem(name: "A", path: "/Apps/A.app")]
        old.columnCount = 7
        old.iconSize = 52
        old.showsAppNames = false
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        json.removeValue(forKey: "moduleOrder")
        json.removeValue(forKey: "rowCount")
        let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored, old)
        XCTAssertEqual(restored.rowCount, 6)
    }

    func testRowsAndAppFirstOrderPersistAndClamp() throws {
        for (saved, expected) in [(Int.min, 1), (6, 6), (Int.max, 20)] {
            var config = PaletteConfiguration()
            config.rowCount = saved
            config.moduleOrder = ["apps", "dock"]
            let restored = try JSONDecoder().decode(PaletteConfiguration.self, from: JSONEncoder().encode(config))
            XCTAssertEqual(restored.rowCount, expected)
            XCTAssertEqual(restored.modules.first?.id, "apps")
        }
    }

    func testSearchIncludesLocalizedNameEnglishFilenameAndBundleID() {
        let notes = LauncherItem(name: "备忘录", path: "/System/Applications/Notes.app", bundleIdentifier: "com.apple.Notes")
        let cafe = LauncherItem(name: "Café", path: "/Applications/Cafe.app")
        let code = LauncherItem(name: "Visual Studio Code", path: "/Applications/Code.app")
        let items = [notes, cafe, code]
        XCTAssertEqual(AppSearch.filter(items, query: "備忘"), [])
        for query in ["备忘", "ＮＯＴＥＳ", "com.apple.notes"] { XCTAssertEqual(AppSearch.filter(items, query: query), [notes]) }
        XCTAssertEqual(AppSearch.filter(items, query: "cafe"), [cafe])
        XCTAssertEqual(AppSearch.filter(items, query: "code visual"), [code])
        XCTAssertEqual(AppSearch.filter(items, query: "  \n "), items)
        XCTAssertEqual(AppSearch.filter(items, query: "no match"), [])
    }

    func testPaginationIncludesEveryItemExactlyOnceAndKeepsOrder() {
        for count in [0, 1, 40, 42, 43, 200, 503] {
            for capacity in [1, 7, 42, 800] {
                let pages = PalettePaging.pageCount(itemCount: count, capacity: capacity)
                let flattened = (0..<pages).flatMap { Array(PalettePaging.range(page: $0, itemCount: count, capacity: capacity)) }
                XCTAssertEqual(flattened, Array(0..<count))
            }
        }
        XCTAssertEqual(PalettePaging.range(page: Int.max, itemCount: 43, capacity: 42), 42..<43)
        XCTAssertEqual(PalettePaging.range(page: -1, itemCount: 43, capacity: 42), 0..<42)
        XCTAssertEqual(PalettePaging.range(page: 1, itemCount: 0, capacity: 0), 0..<0)
    }

    func testDragNeedsHorizontalIntentAndDistance() {
        XCTAssertEqual(PalettePaging.dragDirection(x: -90, y: 10), 1)
        XCTAssertEqual(PalettePaging.dragDirection(x: 90, y: 10), -1)
        XCTAssertEqual(PalettePaging.dragDirection(x: -20, y: 2), 0)
        XCTAssertEqual(PalettePaging.dragDirection(x: -80, y: 100), 0)
    }

    func testPagedPanelAndWholeCellsFitEveryDisplayCorner() {
        for screen in [CGRect(x: -400, y: -300, width: 400, height: 300), CGRect(x: 0, y: 0, width: 1440, height: 850),
                       CGRect(x: -1920, y: 80, width: 1920, height: 1040)] {
            for columns in [1, 7, 40] {
                for rows in [1, 6, 20] {
                    for size in [16, 52, 128] {
                        for spacing in [0, 80] {
                            for names in [true, false] {
                                for pointer in [CGPoint(x: screen.minX, y: screen.minY), CGPoint(x: screen.maxX, y: screen.maxY)] {
                                    let page = PaletteLayout.pagedPresentation(pointer: pointer, visibleFrame: screen, columns: columns,
                                                                              rows: rows, iconSize: size, iconSpacing: spacing, showsAppNames: names)
                                    XCTAssertTrue(screen.contains(page.frame))
                                    XCTAssertLessThanOrEqual(page.metrics.gridWidth + 40 + PaletteLayout.tabRailWidth, page.frame.width)
                                    XCTAssertLessThanOrEqual(page.metrics.contentHeight(itemCount: page.capacity) + PaletteLayout.pagedChromeHeight, page.frame.height)
                                    XCTAssertGreaterThan(page.capacity, 0)
                                    XCTAssertLessThanOrEqual(page.metrics.columns, columns)
                                    XCTAssertLessThanOrEqual(page.rows, rows)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

final class LaunchpadReaderTests: XCTestCase {
    private func fixture(_ sql: String, verify: (URL) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".db")
        defer { try? FileManager.default.removeItem(at: url) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        try verify(url)
    }

    func testReadsPageAndFolderOrderWithoutWritingDatabase() throws {
        try fixture("""
        CREATE TABLE items(rowid INTEGER PRIMARY KEY, parent_id INTEGER, ordering INTEGER, uuid TEXT);
        CREATE TABLE apps(item_id INTEGER PRIMARY KEY, title TEXT, bundleid TEXT, bookmark BLOB);
        INSERT INTO items VALUES(1,0,0,'ROOTPAGE'),(2,1,0,'page1'),(3,1,1,'page2'),(4,2,0,'app1'),
        (5,2,1,'folder'),(6,5,0,'app2'),(7,3,0,'app3'),(8,0,0,'ROOTPAGE_VERS'),(9,8,0,'oldapp'),
        (10,1,0,'HOLDINGPAGE'),(11,10,0,'heldapp');
        INSERT INTO apps VALUES(7,'Last','last',NULL),(6,'Folder app','folder',NULL),(4,'First','first',NULL),
        (9,'Historical app','history',NULL),(11,'Held app','held',NULL);
        """) { url in
            let before = try Data(contentsOf: url)
            XCTAssertEqual(try LaunchpadReader.read(url).map(\.bundleIdentifier), ["first", "folder", "last"])
            XCTAssertEqual(try Data(contentsOf: url), before)
        }
    }

    func testUnsupportedAndMissingDatabaseFailForFallback() throws {
        try fixture("CREATE TABLE unexpected(value TEXT);") { url in XCTAssertThrowsError(try LaunchpadReader.read(url)) }
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try LaunchpadReader.read(missing))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }
}
