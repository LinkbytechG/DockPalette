import Foundation

/// Positions and velocities are measured in pages, independent of the panel's pixel size.
/// The committed page is kept outside this model, so committing cannot reset a moving strip.
public struct PalettePageMotion: Sendable {
    public struct Sample: Equatable, Sendable {
        public let position: Double
        public let velocity: Double
    }

    private struct Spring: Sendable {
        let position: Double
        let velocity: Double
        let start: Double
    }
    public private(set) var targetPage = 0
    public private(set) var renderAnchor = 0
    public private(set) var isDragging = false
    public var isSettling: Bool { spring != nil }
    public var isActive: Bool { isDragging || isSettling }
    private var position = 0.0
    private var dragOrigin = 0.0
    private var dragPage = 0
    private var rawPosition = 0.0
    private var spring: Spring?
    private static let frequency = 17.0

    public init(page: Int = 0) { reset(page: page) }

    public mutating func reset(page: Int) {
        targetPage = max(0, page)
        renderAnchor = targetPage
        position = Double(targetPage)
        rawPosition = position
        dragOrigin = position
        dragPage = targetPage
        spring = nil
        isDragging = false
    }

    public func sample(at time: Double) -> Sample {
        guard let spring else { return Sample(position: position, velocity: 0) }
        let t = max(0, time - spring.start)
        let displacement = spring.position - Double(targetPage)
        let coefficient = spring.velocity + Self.frequency * displacement
        let decay = exp(-Self.frequency * t)
        // Critically damped spring: continuous position and release velocity, without repeated bounce.
        return Sample(position: Double(targetPage) + (displacement + coefficient * t) * decay,
                      velocity: (spring.velocity - Self.frequency * coefficient * t) * decay)
    }

    public mutating func beginDrag(at time: Double, pageCount: Int) {
        position = sample(at: time).position
        dragPage = Self.bounded(Int(position.rounded()), pageCount)
        renderAnchor = dragPage
        let lower = Double(max(0, dragPage - 1))
        let upper = Double(min(max(0, pageCount - 1), dragPage + 1))
        func unRubber(_ distance: Double) -> Double { distance / (0.55 * max(0.01, 1 - distance / 0.32)) }
        dragOrigin = position < lower ? lower - unRubber(lower - position)
            : position > upper ? upper + unRubber(position - upper) : position
        rawPosition = dragOrigin
        targetPage = dragPage
        spring = nil
        isDragging = true
    }

    public mutating func drag(translation: Double, width: Double, pageCount: Int) {
        guard isDragging, width > 0 else { return }
        rawPosition = dragOrigin - translation / width
        // One contact can reveal at most one neighbor. Long pulls beyond it also gain resistance.
        let lower = Double(max(0, dragPage - 1))
        let upper = Double(min(max(0, pageCount - 1), dragPage + 1))
        position = Self.resisted(rawPosition, lower: lower, upper: upper)
    }

    /// A turn commits past 28% of the page, capped in points so a wide panel (16 columns is about
    /// 1440 points) still turns with an ordinary mouse drag instead of depending on release speed.
    public static let maxCommitDistance = 140.0

    public mutating func release(velocity: Double, width: Double, pageCount: Int, at time: Double, cancelled: Bool = false) {
        guard isDragging, width > 0 else { return }
        let pageVelocity = min(8, max(-8, -velocity / width))
        let projected = rawPosition + pageVelocity * 0.18
        let threshold = min(0.28, Self.maxCommitDistance / width)
        let delta = projected > Double(dragPage) + threshold ? 1 : projected < Double(dragPage) - threshold ? -1 : 0
        targetPage = Self.bounded(dragPage + (cancelled ? 0 : delta), pageCount)
        let lower = Double(max(0, dragPage - 1))
        let upper = Double(min(max(0, pageCount - 1), dragPage + 1))
        let excess = max(max(lower - rawPosition, rawPosition - upper), 0)
        let slope = excess > 0 ? 0.55 / pow(1 + excess * 0.55 / 0.32, 2) : 1
        spring = Spring(position: position, velocity: cancelled ? 0 : pageVelocity * slope, start: time)
        isDragging = false
    }

    public mutating func move(to page: Int, at time: Double, pageCount: Int) {
        let current = sample(at: time)
        renderAnchor = Self.bounded(Int(current.position.rounded()), pageCount)
        targetPage = Self.bounded(page, pageCount)
        spring = Spring(position: current.position, velocity: current.velocity, start: time)
        isDragging = false
    }

    /// A frame may finish the motion only after both displacement and speed are imperceptible.
    @discardableResult public mutating func finishIfSettled(at time: Double) -> Bool {
        guard let spring else { return false }
        let current = sample(at: time)
        guard (abs(current.position - Double(targetPage)) < 0.0005 && abs(current.velocity) < 0.008)
                || time - spring.start >= 1.2 else { return false }
        reset(page: targetPage)
        return true
    }

    public static func visiblePages(position: Double, pageCount: Int) -> ClosedRange<Int> {
        let center = bounded(Int(position.rounded()), pageCount)
        return max(0, center - 1)...min(max(0, pageCount - 1), center + 1)
    }

    /// Keep the same prepared neighbors through an adjacent drag and its settling animation.
    /// A distant page-button jump still follows the viewport with a bounded sliding window.
    public var needsSlidingWindow: Bool { !isDragging && abs(targetPage - renderAnchor) > 1 }
    public func residentPages(pageCount: Int) -> ClosedRange<Int> {
        Self.visiblePages(position: Double(renderAnchor), pageCount: pageCount)
    }

    private static func bounded(_ page: Int, _ count: Int) -> Int { min(max(0, page), max(0, count - 1)) }
    private static func resisted(_ value: Double, lower: Double, upper: Double) -> Double {
        func rubber(_ distance: Double) -> Double { 0.32 * (1 - 1 / (1 + distance * 0.55 / 0.32)) }
        if value < lower { return lower - rubber(lower - value) }
        if value > upper { return upper + rubber(value - upper) }
        return value
    }
}

/// Recent movement determines release velocity; holding still before release removes stale momentum.
public struct PaletteDragVelocity: Sendable {
    private var samples: [(position: Double, time: Double)] = []
    public init() {}
    public mutating func add(position: Double, at time: Double) {
        if let last = samples.last, time <= last.time { return }
        if let last = samples.last, time - last.time > 0.08 { samples.removeAll(keepingCapacity: true) }
        samples.append((position, time))
        while samples.count > 2 && samples[1].time < time - 0.08 { samples.removeFirst() }
    }
    public func velocity(at time: Double) -> Double {
        guard let first = samples.first, let last = samples.last, last.time > first.time,
              time - last.time <= 0.08 else { return 0 }
        return (last.position - first.position) / (last.time - first.time)
    }
}
