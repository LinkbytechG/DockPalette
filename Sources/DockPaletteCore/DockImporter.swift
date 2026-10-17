import Foundation

public enum DockImportError: LocalizedError {
    case invalidPreferences
    case noApplications
    public var errorDescription: String? {
        switch self {
        case .invalidPreferences: return "无法读取 Dock 的固定应用列表。请稍后重试，或手动添加应用。"
        case .noApplications: return "Dock 中没有找到可导入的应用。你仍然可以手动添加。"
        }
    }
}

public enum DockImporter {
    /// Reads pinned application tiles only. Never writes to Dock preferences.
    public static func parse(_ data: Data) throws -> [LauncherItem] {
        guard let root = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DockImportError.invalidPreferences
        }
        return try parse(persistentApps: root["persistent-apps"])
    }

    /// Accepts the `persistent-apps` value as read from the Dock's preferences domain.
    /// An empty but valid array returns no items; deciding whether that may replace a list is the caller's job.
    public static func parse(persistentApps value: Any?) throws -> [LauncherItem] {
        guard let tiles = value as? [[String: Any]] else { throw DockImportError.invalidPreferences }
        let items = tiles.compactMap { tile -> LauncherItem? in
            guard tile["tile-type"] as? String == "file-tile",
                  let info = tile["tile-data"] as? [String: Any],
                  let fileData = info["file-data"] as? [String: Any],
                  let rawPath = fileData["_CFURLString"] as? String else { return nil }
            let url: URL
            if rawPath.hasPrefix("/") {
                url = URL(fileURLWithPath: rawPath)
            } else if let fileURL = URL(string: rawPath), fileURL.isFileURL,
                      fileURL.host == nil || fileURL.host == "" || fileURL.host == "localhost" {
                url = fileURL
            } else {
                return nil
            }
            guard url.pathExtension.lowercased() == "app" else { return nil }
            let name = (info["file-label"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? url.deletingPathExtension().lastPathComponent
            return LauncherItem(name: name, path: url.path,
                                bundleIdentifier: info["bundle-identifier"] as? String)
        }
        return LauncherItem.unique(items)
    }
}
