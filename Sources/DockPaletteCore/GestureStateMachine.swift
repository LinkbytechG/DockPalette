import Foundation

public struct GestureStateMachine {
    public enum Action: Equatable { case none, show, finish }
    private var origin: CGPoint?
    private var isShowing = false
    private var cancelled = false
    public init() {}

    public mutating func update(chordPressed: Bool, pointer: CGPoint) -> Action {
        guard chordPressed else {
            let shouldFinish = isShowing && !cancelled
            origin = nil
            isShowing = false
            cancelled = false
            return shouldFinish ? .finish : .none
        }
        guard !cancelled else { return .none }
        guard let origin else { self.origin = pointer; return .none }
        if !isShowing && hypot(pointer.x - origin.x, pointer.y - origin.y) >= 10 {
            isShowing = true
            return .show
        }
        return .none
    }

    /// Escape/outside click must not launch anything when the held keys are released.
    public mutating func cancel() { cancelled = true; isShowing = false }
}
