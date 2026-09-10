import Foundation

public enum RunningAppList {
    /// Keep familiar Dock-list positions, then existing running entries; append newly opened apps.
    /// Always return current metadata, never an item retained from a previous snapshot.
    public static func ordered(_ current: [LauncherItem], preferred: [LauncherItem], previous: [LauncherItem]) -> [LauncherItem] {
        let items = LauncherItem.unique(current)
        var rank: [String: Int] = [:]
        for item in preferred + previous + items where rank[item.id] == nil { rank[item.id] = rank.count }
        return items.sorted { rank[$0.id, default: 0] < rank[$1.id, default: 0] }
    }
}
