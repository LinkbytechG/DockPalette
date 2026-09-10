import Foundation

public struct ConfigurationFile {
    public let url: URL
    public init(url: URL) { self.url = url }
    public func load() throws -> PaletteConfiguration? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let result = try JSONDecoder().decode(PaletteConfiguration.self, from: Data(contentsOf: url))
        guard result.schemaVersion == 1 else {
            throw CocoaError(.coderReadCorrupt)
        }
        return result
    }
    public func save(_ configuration: PaletteConfiguration) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(configuration).write(to: url, options: .atomic)
    }
}
