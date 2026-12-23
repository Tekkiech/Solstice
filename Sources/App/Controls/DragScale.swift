import CoreGraphics

/// Turns a pointer's travel along one axis into a value, for controls that are drawn by hand.
/// Dragging moves the value from where it was, so taking hold of a thumb never makes it jump.
struct DragScale {
    let range: ClosedRange<Double>
    /// Positions of the ends of the range. The first may be the larger one: up is less on screen.
    let from: CGFloat
    let to: CGFloat
    /// Values are rounded to this, and to a tenth of it while Option is held.
    let step: Double

    /// Where the current drag, or its fine part, began.
    struct Anchor: Equatable {
        var value: Double
        var position: CGFloat
        var fine: Bool
    }

    func position(of value: Double) -> CGFloat {
        let t = (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)
        return from + (to - from) * t
    }

    /// The value a click at a position asks for.
    func value(at position: CGFloat) -> Double {
        rounded(range.lowerBound + Double((position - from) / (to - from)) * (range.upperBound - range.lowerBound), fine: false)
    }

    /// The value after moving to `position` in a drag that began at `origin`. The drag counts from where the
    /// button went down, not from where it was recognised, or the thumb would trail the pointer. Pressing or
    /// releasing Option starts a new part of it, so the thumb does not jump then either.
    func drag(from origin: CGFloat, to position: CGFloat, value: Double, fine: Bool, anchor: inout Anchor?) -> Double {
        let start: Anchor
        if let anchor, anchor.fine == fine { start = anchor } else {
            start = Anchor(value: value, position: anchor == nil ? origin : position, fine: fine)
            anchor = start
        }
        let travel = Double((position - start.position) / (to - from)) * (range.upperBound - range.lowerBound)
        return rounded(start.value + travel * (fine ? 0.1 : 1), fine: fine)
    }

    private func rounded(_ value: Double, fine: Bool) -> Double {
        let step = fine ? step / 10 : step
        return min(max((value / step).rounded() * step, range.lowerBound), range.upperBound)
    }
}
