import Foundation
import SQLite3

public struct LaunchpadRecord: Sendable {
    public let name: String
    public let bundleIdentifier: String
    public let bookmark: Data?
}

public enum LaunchpadReader {
    public enum ReadError: Error { case unavailable, unsupportedSchema }

    /// Launchpad's schema is not a public contract. Open read-only and let callers fall back on failure.
    public static func read(_ url: URL) throws -> [LaunchpadRecord] {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            if database != nil { sqlite3_close(database) }
            throw ReadError.unavailable
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 100)
        let sql = """
        WITH RECURSIVE tree(id, path, depth) AS (
          SELECT rowid, printf('%010d', ordering), 0 FROM items
          WHERE uuid = 'ROOTPAGE' OR (parent_id = 0 AND NOT EXISTS (SELECT 1 FROM items WHERE uuid = 'ROOTPAGE'))
          UNION ALL
          SELECT i.rowid, t.path || '/' || printf('%010d', i.ordering), t.depth + 1
          FROM items i JOIN tree t ON i.parent_id = t.id
          WHERE t.depth < 16 AND COALESCE(i.uuid, '') NOT LIKE 'HOLDINGPAGE%'
        )
        SELECT a.title, a.bundleid, a.bookmark FROM apps a
        JOIN tree t ON t.id = a.item_id
        ORDER BY t.path, a.item_id
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { throw ReadError.unsupportedSchema }
        defer { sqlite3_finalize(statement) }
        var result: [LaunchpadRecord] = []
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            if let name = sqlite3_column_text(statement, 0), let bundle = sqlite3_column_text(statement, 1) {
                let bookmark = sqlite3_column_blob(statement, 2).map {
                    Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, 2)))
                }
                result.append(LaunchpadRecord(name: String(cString: name), bundleIdentifier: String(cString: bundle), bookmark: bookmark))
            }
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw ReadError.unavailable }
        return result
    }
}
