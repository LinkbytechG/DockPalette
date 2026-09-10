import Foundation

/// One finger-contact sequence produces at most one page turn; momentum cannot turn another page.
public struct PaletteScrollPaging: Sendable {
    public enum Phase: Sendable { case unphased, mayBegin, began, changed, ended, cancelled }
    public struct Release: Equatable, Sendable {
        public let translation: Double
        public let velocity: Double
        public let cancelled: Bool
        public init(translation: Double = 0, velocity: Double = 0, cancelled: Bool = false) {
            self.translation = translation; self.velocity = velocity; self.cancelled = cancelled
        }
    }
    public enum Update: Equatable, Sendable { case ignored, tracking(Double), finished(Release) }
    private enum Axis: Sendable { case undecided, horizontal, vertical }
    private var axis = Axis.undecided
    private var x = 0.0
    private var y = 0.0
    private var velocity = PaletteDragVelocity()
    private var lastTimestamp: Double?
    public private(set) var isActive = false
    public var isHorizontal: Bool { isActive && axis == .horizontal }

    public init() {}
    public mutating func reset() { self = Self() }

    public mutating func receive(x deltaX: Double, y deltaY: Double, phase: Phase, momentum: Bool = false, timestamp: Double? = nil) -> Update {
        guard !momentum else { return .ignored }
        if phase == .began || phase == .mayBegin {
            reset()
            isActive = true
        } else if phase == .unphased && !isActive {
            isActive = true
        }
        // Do not adopt the tail of a gesture begun over another control or before reopening the panel.
        guard isActive else { return .ignored }
        if phase == .cancelled { return finish(cancelled: true, timestamp: timestamp) }
        x += deltaX
        y += deltaY
        if let timestamp {
            velocity.add(position: x, at: timestamp)
            lastTimestamp = timestamp
        }
        if axis == .undecided {
            if abs(x) >= 6 && abs(x) > abs(y) * 1.2 { axis = .horizontal }
            else if abs(y) >= 6 && abs(y) > abs(x) * 1.2 { axis = .vertical }
        }
        if phase == .ended { return finish(timestamp: timestamp) }
        return isHorizontal ? .tracking(x) : .ignored
    }

    /// Used at finger-up, or after a quiet interval for devices without phase events.
    public mutating func finish(cancelled: Bool = false, timestamp: Double? = nil) -> Update {
        let horizontal = isHorizontal
        let release = Release(translation: x, velocity: cancelled ? 0 : velocity.velocity(at: timestamp ?? lastTimestamp ?? 0), cancelled: cancelled)
        reset()
        return horizontal ? .finished(release) : .ignored
    }
}
