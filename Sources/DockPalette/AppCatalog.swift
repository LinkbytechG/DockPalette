import AppKit
import DockPaletteCore

struct AppCatalogSnapshot: Sendable {
    let items: [LauncherItem]
    let source: String
}

enum AppBundleInfo {
    /// Names follow the user's language because Info.plist allows mixed localizations; without it,
    /// system apps would be named in English (Mail rather than 邮件).
    static func displayName(of bundle: Bundle, at url: URL) -> String {
        if let name = bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String { return name }
        let shown = FileManager.default.displayName(atPath: url.path)
        return shown.lowercased().hasSuffix(".app") ? String(shown.dropLast(4)) : shown
    }

    /// An unbundled development build has no identifier; it must not match every app that also lacks one.
    static func isSameApp(_ identifier: String?, as own: String?) -> Bool {
        guard let identifier, let own else { return false }
        return identifier == own
    }
}

extension LauncherItem {
    /// The saved path, or the same app found again by bundle identifier after it moved.
    var resolvedURL: URL? {
        if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        return bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }
}

enum AppCatalog {
    /// `includesLaunchpad: false` skips Launchpad's database (frozen since macOS 26) and lists the app folders by name.
    static func load(excluding identifier: String?, includesLaunchpad: Bool = true) -> AppCatalogSnapshot {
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
        for database in includesLaunchpad ? databaseCandidates() : [] {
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
              let bundle = Bundle(url: url), !AppBundleInfo.isSameApp(bundle.bundleIdentifier, as: identifier),
              bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true else { return nil }
        return LauncherItem(name: AppBundleInfo.displayName(of: bundle, at: url), path: url.path,
                            bundleIdentifier: bundle.bundleIdentifier)
    }

    private static func databaseCandidates() -> [URL] {
        let manager = FileManager.default
        // The per-user Darwin directory, not TMPDIR's parent: a custom TMPDIR from a shell would point elsewhere.
        let userDirectory = darwinUserDirectory()
            ?? manager.temporaryDirectory.deletingLastPathComponent().appendingPathComponent("0", isDirectory: true)
        let current = userDirectory.appendingPathComponent("com.apple.dock.launchpad/db/db")
        let old = manager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dock")
        let legacy = ((try? manager.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "db" && $0.lastPathComponent != "desktoppicture.db" }
            .sorted { $0.path < $1.path }
        return [current] + legacy
    }

    static func darwinUserDirectory() -> URL? {
        let length = confstr(_CS_DARWIN_USER_DIR, nil, 0)
        guard length > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: length)
        guard confstr(_CS_DARWIN_USER_DIR, &buffer, length) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
    }
}
