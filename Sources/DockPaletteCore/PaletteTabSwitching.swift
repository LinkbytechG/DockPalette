import Foundation

public struct PaletteTabSwitching: Codable, Equatable, Sendable {
    public var scrollEnabled = true
    public var scrollModifiers: Set<GestureModifier> = [.control]
    /// Plain scrolling switches tabs vertically; horizontal scrolling still turns pages.
    public var scrollWithoutModifiers = false
    public init() {}

    private enum CodingKeys: String, CodingKey { case scrollEnabled, scrollModifiers, scrollWithoutModifiers }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        scrollEnabled = values.lenient(Bool.self, forKey: .scrollEnabled) ?? true
        scrollModifiers = values.lenientModifiers(forKey: .scrollModifiers) ?? [.control]
        scrollWithoutModifiers = values.lenient(Bool.self, forKey: .scrollWithoutModifiers) ?? false
    }

    public func matches(_ modifiers: Set<GestureModifier>) -> Bool {
        guard scrollEnabled else { return false }
        if scrollWithoutModifiers { return modifiers.isEmpty }
        return !scrollModifiers.isEmpty && modifiers == scrollModifiers
    }

    /// A key chord reserves the whole scroll for tab switching; plain scrolling shares it with paging.
    public var reservesScroll: Bool { !scrollWithoutModifiers }

    public static func destination(current: String, order: [String], delta: Int) -> String? {
        guard order.count > 1, let index = order.firstIndex(of: current) else { return nil }
        return order[((index + delta % order.count) % order.count + order.count) % order.count]
    }
}

/// One wheel burst or finger contact switches at most one tab, including free-spinning wheels.
public struct PaletteTabScroll: Sendable {
    public enum Action: Equatable, Sendable { case passThrough, consumed, switchTab(Int) }
    private enum Axis: Sendable { case undecided, vertical, horizontal }
    private var accumulatedY = 0.0
    private var didSwitch = false
    private var contactActive = false
    private var lastEvent: Double?
    private var axis = Axis.undecided
    private var totalX = 0.0
    private var totalY = 0.0
    public init() {}
    public mutating func reset() { self = Self() }

    /// Negative `y` (content moving up, as AppKit reports it) selects the next tab, like scrolling a list.
    /// With `exclusive` false, undecided and horizontal input is left to paging and only a vertical scroll is claimed.
    public mutating func receive(x: Double, y: Double, precise: Bool, phase: PaletteScrollPaging.Phase,
                                 momentum: Bool = false, matches: Bool, exclusive: Bool = true, timestamp: Double) -> Action {
        guard matches else { reset(); return .passThrough }
        var unclaimed: Action { exclusive || axis == .vertical ? .consumed : .passThrough }
        guard !momentum else { return unclaimed }
        if phase == .began || phase == .mayBegin
            || (phase == .unphased && lastEvent.map { timestamp - $0 > 0.22 || timestamp < $0 } != false) {
            reset()
        }
        if phase == .began || phase == .mayBegin { contactActive = true }
        if phase == .changed && !contactActive { return unclaimed }
        lastEvent = timestamp
        if phase == .ended || phase == .cancelled {
            // Paging still needs the end of a horizontal contact.
            let action = unclaimed
            reset()
            return action
        }
        guard !didSwitch, x.isFinite, y.isFinite else { return unclaimed }
        if !exclusive {
            if axis == .undecided {
                totalX += x
                totalY += y
                let minimum = precise ? 6.0 : 0.1
                if abs(totalX) >= minimum && abs(totalX) > abs(totalY) * 1.2 { axis = .horizontal }
                else if abs(totalY) >= minimum && abs(totalY) > abs(totalX) * 1.2 { axis = .vertical }
            }
            guard axis == .vertical else { return .passThrough }
        }
        guard abs(y) > abs(x) * 1.2 else { return .consumed }
        accumulatedY += y
        guard abs(accumulatedY) >= (precise ? 24 : 0.1) else { return .consumed }
        didSwitch = true
        return .switchTab(accumulatedY < 0 ? 1 : -1)
    }
}
