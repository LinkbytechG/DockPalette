import AppKit
import DockPaletteCore

struct AppCatalogSnapshot: Sendable {
    let items: [LauncherItem]
    let source: String
}

enum AppCatalog {
    static func load(excluding identifier: String?) -> AppCatalogSnapshot {
        let manager = FileManager.default
        let roots = [URL(fileURLWithPath: "/Applications"), manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
                     URL(fileURLWithPath: "/System/Applications"), URL(fileURLWithPath: "/System/Library/CoreServices/Applications")]
        var installed: [LauncherItem] = []
        for root in roots {
            guard let enumerator = manager.enumerator(at: root, includingPropertiesForKeys: [.isApplicationKey],
                                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "app" {
                if let item = item(at: url, excluding: identifier) { installed.append(item) }
            }
        }
        installed = LauncherItem.unique(installed.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
        })
        let indexed = Dictionary(installed.compactMap { item in item.bundleIdentifier.map { ($0, item) } }, uniquingKeysWith: { a, _ in a })
        var launchpad: [LauncherItem] = []
        for database in databaseCandidates() {
            guard let records = try? LaunchpadReader.read(database), !records.isEmpty else { continue }
            for record in records {
                if var known = indexed[record.bundleIdentifier] {
                    if !record.name.isEmpty { known.name = record.name }
                    launchpad.append(known)
                    continue
                }
                var url: URL?
                if let bookmark = record.bookmark {
                    var stale = false
                    url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                   relativeTo: nil, bookmarkDataIsStale: &stale)
                }
                if url.map({ !manager.fileExists(atPath: $0.path) }) ?? true {
                    url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.bundleIdentifier)
                }
                if let url, var item = item(at: url, excluding: identifier) {
                    if !record.name.isEmpty { item.name = record.name }
                    launchpad.append(item)
                }
            }
            if !launchpad.isEmpty { break }
        }
        return AppCatalogSnapshot(items: LauncherItem.unique(launchpad + installed),
                                  source: launchpad.isEmpty ? "应用目录" : "Launchpad + 应用目录")
    }

    private static func item(at url: URL, excluding identifier: String?) -> LauncherItem? {
        guard url.isFileURL, url.pathExtension.lowercased() == "app", FileManager.default.fileExists(atPath: url.path),
              let bundle = Bundle(url: url), bundle.bundleIdentifier != identifier,
              bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true else { return nil }
        let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return LauncherItem(name: name, path: url.path, bundleIdentifier: bundle.bundleIdentifier)
    }

    private static func databaseCandidates() -> [URL] {
        let manager = FileManager.default
        let current = manager.temporaryDirectory.deletingLastPathComponent().appendingPathComponent("0/com.apple.dock.launchpad/db/db")
        let old = manager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dock")
        let legacy = ((try? manager.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "db" && $0.lastPathComponent != "desktoppicture.db" }
            .sorted { $0.path < $1.path }
        return [current] + legacy
    }
}
