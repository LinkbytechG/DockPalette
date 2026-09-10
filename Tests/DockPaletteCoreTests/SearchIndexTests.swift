import XCTest
@testable import DockPaletteCore

final class SearchIndexTests: XCTestCase {
    func testCachedSearchMatchesExistingSearchAcrossLanguagesAndKeepsOrder() {
        let items = [LauncherItem(name: "备忘录", path: "/System/Applications/Notes.app", bundleIdentifier: "com.apple.Notes"),
                     LauncherItem(name: "Café", path: "/Apps/Cafe.app"),
                     LauncherItem(name: "Visual Studio Code", path: "/Apps/Code.app", bundleIdentifier: "com.microsoft.VSCode")]
        let index = AppSearchIndex(items)
        for query in ["", " \n ", "备忘", "ＮＯＴＥＳ", "cafe", "code visual", "com.apple", "not found"] {
            XCTAssertEqual(index.filter(query: query), AppSearch.filter(items, query: query))
        }
        XCTAssertEqual(index.filter(query: ""), items)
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
