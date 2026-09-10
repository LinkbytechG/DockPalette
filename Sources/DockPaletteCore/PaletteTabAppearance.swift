import Foundation

/// Explicit sRGB values; absent overrides retain the platform's dynamic colors.
public struct PaletteRGBColor: Codable, Equatable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

public enum PaletteTabColorRole: Sendable {
    case selectedBackground, selectedText, unselectedBackground, unselectedText
}

public struct PaletteTabAppearance: Codable, Equatable, Sendable {
    public var selectedBackground: PaletteRGBColor?
    public var selectedText: PaletteRGBColor?
    public var unselectedBackground: PaletteRGBColor?
    public var unselectedText: PaletteRGBColor?

    public init() {}

    public subscript(role: PaletteTabColorRole) -> PaletteRGBColor? {
        get {
            switch role {
            case .selectedBackground: return selectedBackground
            case .selectedText: return selectedText
            case .unselectedBackground: return unselectedBackground
            case .unselectedText: return unselectedText
            }
        }
        set {
            switch role {
            case .selectedBackground: selectedBackground = newValue
            case .selectedText: selectedText = newValue
            case .unselectedBackground: unselectedBackground = newValue
            case .unselectedText: unselectedText = newValue
            }
        }
    }
}
