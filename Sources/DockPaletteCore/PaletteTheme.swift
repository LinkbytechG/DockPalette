import Foundation

public struct PaletteTheme: Codable, Equatable, Sendable {
    public static let defaultDotSize = 4
    public static let dotSizeRange = 2...16
    /// Nil retains the system's dynamic teal, including light/dark appearance changes.
    public var accent: PaletteRGBColor?
    /// Independent of the accent; nil retains dynamic teal for running-app markers.
    public var runningDotColor: PaletteRGBColor?
    public private(set) var dotSize: Int

    public init(accent: PaletteRGBColor? = nil, runningDotColor: PaletteRGBColor? = nil,
                dotSize: Int = defaultDotSize) {
        self.accent = accent
        self.runningDotColor = runningDotColor
        self.dotSize = Self.clampedDotSize(dotSize)
    }

    public mutating func setDotSize(_ value: Int) { dotSize = Self.clampedDotSize(value) }

    private static func clampedDotSize(_ value: Int) -> Int {
        min(dotSizeRange.upperBound, max(dotSizeRange.lowerBound, value))
    }

    private enum CodingKeys: String, CodingKey { case accent, runningDotColor, dotSize }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let accent = try values.decodeIfPresent(PaletteRGBColor.self, forKey: .accent)
        // Older versions shared the accent with the markers. Preserve that appearance once.
        let runningDotColor = try values.contains(.runningDotColor)
            ? values.decodeIfPresent(PaletteRGBColor.self, forKey: .runningDotColor) : accent
        self.init(accent: accent, runningDotColor: runningDotColor,
                  dotSize: try values.decodeIfPresent(Int.self, forKey: .dotSize) ?? Self.defaultDotSize)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(accent, forKey: .accent)
        // Explicit null distinguishes an independent default marker from a legacy shared color.
        try values.encode(runningDotColor, forKey: .runningDotColor)
        try values.encode(dotSize, forKey: .dotSize)
    }
}
