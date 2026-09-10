import Foundation

public enum PaletteScreenTarget: String, Codable, CaseIterable, Sendable {
    case pointer, primary, specified

    public var title: String {
        switch self {
        case .pointer: return "鼠标所在屏幕"
        case .primary: return "主屏幕"
        case .specified: return "指定屏幕"
        }
    }
}

public enum PalettePosition: String, Codable, CaseIterable, Sendable {
    case nearPointer, center, topCenter, bottomCenter

    public var title: String {
        switch self {
        case .nearPointer: return "靠近鼠标"
        case .center: return "屏幕居中"
        case .topCenter: return "上方居中"
        case .bottomCenter: return "下方居中"
        }
    }
}

public struct PaletteDisplay: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let isPrimary: Bool

    public init(id: String, name: String, frame: CGRect, visibleFrame: CGRect, isPrimary: Bool) {
        self.id = id
        self.name = name
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.isPrimary = isPrimary
    }
}

public struct PalettePlacement: Codable, Equatable, Sendable {
    public var screen: PaletteScreenTarget = .pointer
    public var position: PalettePosition = .nearPointer
    public var displayID: String?
    public var displayName: String?

    public init() {}

    private enum CodingKeys: String, CodingKey { case screen, position, displayID, displayName }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        screen = PaletteScreenTarget(rawValue: try values.decodeIfPresent(String.self, forKey: .screen) ?? "") ?? .pointer
        position = PalettePosition(rawValue: try values.decodeIfPresent(String.self, forKey: .position) ?? "") ?? .nearPointer
        displayID = try values.decodeIfPresent(String.self, forKey: .displayID)
        displayName = try values.decodeIfPresent(String.self, forKey: .displayName)
    }

    public func resolvedDisplay(in displays: [PaletteDisplay], pointer: CGPoint) -> PaletteDisplay? {
        let primary = displays.first(where: \.isPrimary) ?? displays.first
        let pointerDisplay = displays.first { $0.frame.contains(pointer) } ?? primary
        switch screen {
        case .pointer: return pointerDisplay
        case .primary: return primary
        // Keep the saved identity when disconnected so reconnecting restores the user's choice.
        case .specified: return displays.first { $0.id == displayID } ?? pointerDisplay
        }
    }

    public func resolvedPosition(on display: PaletteDisplay, pointer: CGPoint) -> PalettePosition {
        position == .nearPointer && !display.frame.contains(pointer) ? .center : position
    }
}
