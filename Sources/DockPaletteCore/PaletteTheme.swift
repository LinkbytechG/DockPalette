import Foundation

public struct PaletteTheme: Codable, Equatable, Sendable {
    public static let defaultDotSize = 4
    public static let dotSizeRange = 2...16
    /// Nil retains the system's dynamic teal, including light/dark appearance changes.
    public var accent: PaletteRGBColor?
    public private(set) var dotSize: Int

    public init(accent: PaletteRGBColor? = nil, dotSize: Int = defaultDotSize) {
        self.accent = accent
        self.dotSize = Self.clampedDotSize(dotSize)
    }

    public mutating func setDotSize(_ value: Int) { dotSize = Self.clampedDotSize(value) }

    private static func clampedDotSize(_ value: Int) -> Int {
        min(dotSizeRange.upperBound, max(dotSizeRange.lowerBound, value))
    }

    private enum CodingKeys: String, CodingKey { case accent, dotSize }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(accent: try values.decodeIfPresent(PaletteRGBColor.self, forKey: .accent),
                  dotSize: try values.decodeIfPresent(Int.self, forKey: .dotSize) ?? Self.defaultDotSize)
    }
}
