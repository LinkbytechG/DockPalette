import Foundation

public struct ActivationStateMachine {
    public enum Action: Equatable { case none, show, finish }
    private var origin: CGPoint?
    private var triggered = false
    private var cancelled = false
    public init() {}

    /// `mouseButtonDown` reports any physical button held during this sample.
    public mutating func update(held: Bool, pointer: CGPoint, mouseAction: ActivationMouseAction,
                                clickedButton: Int? = nil, mouseButtonDown: Bool = false) -> Action {
        guard held else {
            let finish = triggered && !cancelled
            self = Self()
            return finish ? .finish : .none
        }
        guard !cancelled, !triggered else { return .none }
        // Option-Command dragging (Finder aliases, three-finger drag) is not a summon gesture.
        // Ignore the rest of this hold so the drop and its follow-up movement cannot open the panel either.
        if mouseAction == .move && mouseButtonDown { cancelled = true; return .none }
        if origin == nil { origin = pointer }
        let shouldShow: Bool
        switch mouseAction {
        case .none: shouldShow = true
        case .move: shouldShow = hypot(pointer.x - origin!.x, pointer.y - origin!.y) >= 10
        case .leftClick, .rightClick, .middleClick: shouldShow = clickedButton == mouseAction.buttonNumber
        }
        guard shouldShow else { return .none }
        triggered = true
        return .show
    }

    public mutating func cancel() { cancelled = true; triggered = false }
}

/// Pair a consumed trigger-down with its release, even if modifiers change in between.
public struct MouseTriggerCapture {
    private var buttons = Set<Int>()
    public init() {}
    public mutating func consume(button: Int, isDown: Bool, matchesTrigger: Bool) -> Bool {
        if isDown {
            if matchesTrigger { buttons.insert(button) }
            return matchesTrigger
        }
        return buttons.remove(button) != nil
    }
}
