import Foundation

public enum ConfigurationFileError: LocalizedError, Equatable {
    case unsupportedSchema(Int)
    public var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let version): return "配置版本 \(version) 来自更新的 DockPalette，当前版本无法读取。"
        }
    }
}

public struct ConfigurationFile {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> PaletteConfiguration? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let result = try JSONDecoder().decode(PaletteConfiguration.self, from: Data(contentsOf: url))
        guard result.schemaVersion == 1 else {
            throw ConfigurationFileError.unsupportedSchema(result.schemaVersion)
        }
        return result
    }
    public func save(_ configuration: PaletteConfiguration) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(configuration).write(to: url, options: .atomic)
    }

    /// Moves an unreadable file aside (never deletes it) so the user can start over and still inspect the original.
    @discardableResult
    public func backUpUnreadableFile(now: Date = Date()) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stem = url.deletingPathExtension().lastPathComponent + ".corrupt-" + formatter.string(from: now)
        let directory = url.deletingLastPathComponent()
        var backup = directory.appendingPathComponent(stem + ".json")
        var suffix = 2
        while FileManager.default.fileExists(atPath: backup.path) {
            backup = directory.appendingPathComponent("\(stem)-\(suffix).json")
            suffix += 1
        }
        try FileManager.default.moveItem(at: url, to: backup)
        return backup
    }

    /// DecodingError's own description only says "the data is missing"; name the field that failed.
    public static func describe(_ error: Error) -> String {
        guard let error = error as? DecodingError else { return error.localizedDescription }
        func field(_ path: [CodingKey]) -> String {
            let text = path.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
            return text.hasPrefix(".") ? String(text.dropFirst()) : text
        }
        switch error {
        case .keyNotFound(let key, let context):
            return "缺少字段 \(field(context.codingPath + [key]))。"
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "字段 \(field(context.codingPath)) 的类型不正确。"
        case .dataCorrupted(let context):
            return context.codingPath.isEmpty ? "文件不是有效的 JSON。" : "字段 \(field(context.codingPath)) 的值无法识别。"
        @unknown default:
            return error.localizedDescription
        }
    }
}
