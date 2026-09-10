import Foundation

public enum RunningAppList {
    /// Compare identity and path against the full fixed list, before applying any search query.
    public static func excludingFixed(_ running: [LauncherItem], fixed: [LauncherItem]) -> [LauncherItem] {
        let identities = Set(fixed.map(\.id))
        let paths = Set(fixed.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
        return running.filter { !identities.contains($0.id) && !paths.contains(URL(fileURLWithPath: $0.path).standardizedFileURL.path) }
    }

    /// Keep familiar Dock-list positions, then existing running entries; append newly opened apps.
    /// Always return current metadata, never an item retained from a previous snapshot.
    public static func ordered(_ current: [LauncherItem], preferred: [LauncherItem], previous: [LauncherItem]) -> [LauncherItem] {
        let items = LauncherItem.unique(current)
        var rank: [String: Int] = [:]
        for item in preferred + previous + items where rank[item.id] == nil { rank[item.id] = rank.count }
        return items.sorted { rank[$0.id, default: 0] < rank[$1.id, default: 0] }
    }
}
