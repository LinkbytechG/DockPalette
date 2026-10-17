import Foundation

public struct PaletteTabSwitching: Codable, Equatable, Sendable {
    public var scrollEnabled = true
    public var scrollModifiers: Set<GestureModifier> = [.control]
    public init() {}

    private enum CodingKeys: String, CodingKey { case scrollEnabled, scrollModifiers }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        scrollEnabled = values.lenient(Bool.self, forKey: .scrollEnabled) ?? true
        scrollModifiers = values.lenientModifiers(forKey: .scrollModifiers) ?? [.control]
    }

    public func matches(_ modifiers: Set<GestureModifier>) -> Bool {
        scrollEnabled && !scrollModifiers.isEmpty && modifiers == scrollModifiers
    }

    public static func destination(current: String, order: [String], delta: Int) -> String? {
        guard order.count > 1, let index = order.firstIndex(of: current) else { return nil }
        return order[((index + delta % order.count) % order.count + order.count) % order.count]
    }
}

/// One wheel burst or finger contact switches at most one tab, including free-spinning wheels.
public struct PaletteTabScroll: Sendable {
    public enum Action: Equatable, Sendable { case passThrough, consumed, switchTab(Int) }
    private var accumulatedY = 0.0
    private var didSwitch = false
    private var contactActive = false
    private var lastEvent: Double?
    public init() {}
    public mutating func reset() { accumulatedY = 0; didSwitch = false; contactActive = false; lastEvent = nil }

    public mutating func receive(x: Double, y: Double, precise: Bool, phase: PaletteScrollPaging.Phase,
                                 momentum: Bool = false, matches: Bool, timestamp: Double) -> Action {
        guard matches else { reset(); return .passThrough }
        guard !momentum else { return .consumed }
        if phase == .began || phase == .mayBegin
            || (phase == .unphased && lastEvent.map { timestamp - $0 > 0.22 || timestamp < $0 } != false) {
            reset()
        }
        if phase == .began || phase == .mayBegin { contactActive = true }
        if phase == .changed && !contactActive { return .consumed }
        lastEvent = timestamp
        if phase == .ended || phase == .cancelled { reset(); return .consumed }
        guard !didSwitch, x.isFinite, y.isFinite, abs(y) > abs(x) * 1.2 else { return .consumed }
        accumulatedY += y
        guard abs(accumulatedY) >= (precise ? 24 : 0.1) else { return .consumed }
        didSwitch = true
        return .switchTab(accumulatedY < 0 ? 1 : -1)
    }
}
