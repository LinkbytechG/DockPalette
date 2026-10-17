import Foundation

// Usage: swift scripts/MakeAlias.swift <target folder> <alias path>
// A Finder alias is an ordinary small file to sync clients; a symbolic link could make them follow it into the target.
let target = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let alias = URL(fileURLWithPath: CommandLine.arguments[2])
let bookmark = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
try? FileManager.default.removeItem(at: alias)
try URL.writeBookmarkData(bookmark, to: alias)
