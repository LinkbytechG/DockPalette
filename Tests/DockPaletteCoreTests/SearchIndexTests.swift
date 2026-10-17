import XCTest
@testable import DockPaletteCore

final class SearchIndexTests: XCTestCase {
    func testCachedSearchMatchesAcrossLanguagesAndKeepsOrder() {
        let notes = LauncherItem(name: "备忘录", path: "/System/Applications/Notes.app", bundleIdentifier: "com.apple.Notes")
        let cafe = LauncherItem(name: "Café", path: "/Apps/Cafe.app")
        let code = LauncherItem(name: "Visual Studio Code", path: "/Apps/Code.app", bundleIdentifier: "com.microsoft.VSCode")
        let items = [notes, cafe, code]
        let index = AppSearchIndex(items)
        let expected: [(String, [LauncherItem])] = [("", items), (" \n ", items), ("备忘", [notes]), ("ＮＯＴＥＳ", [notes]),
                                                    ("cafe", [cafe]), ("code visual", [code]), ("com.apple", [notes]), ("not found", [])]
        for (query, result) in expected { XCTAssertEqual(index.filter(query: query), result, query) }
    }

    func testReplacingCatalogIndexDropsRemovedAppsAndUsesUpdatedNamesAndPaths() {
        let original = LauncherItem(name: "Old", path: "/Old/A.app", bundleIdentifier: "app.a")
        let updated = LauncherItem(name: "更新后的名字", path: "/New/B.app", bundleIdentifier: "app.a")
        let removed = LauncherItem(name: "Removed", path: "/Apps/Removed.app")
        var index = AppSearchIndex([original, removed])
        XCTAssertEqual(index.filter(query: "old"), [original])
        index = AppSearchIndex([updated])
        XCTAssertEqual(index.filter(query: "old"), [])
        XCTAssertEqual(index.filter(query: "removed"), [])
        XCTAssertEqual(index.filter(query: "更新"), [updated])
        XCTAssertEqual(index.filter(query: "b app.a"), [updated])
        XCTAssertEqual(AppSearchIndex([]).filter(query: "anything"), [])
    }
}
