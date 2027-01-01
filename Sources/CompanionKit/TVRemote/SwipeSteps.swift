/// Turns a finger moving over the swipe pad into presses of the arrows: one for every step it travels. A finger that
/// hardly moves is OK.
public struct SwipeSteps: Sendable {
    private let step: Double
    private var from: (x: Double, y: Double) = (0, 0)
    private var hasMoved = false

    public init(step: Double = 60) { self.step = step }

    /// The finger is now this far from where it came down.
    public mutating func move(x: Double, y: Double) -> [KeyCode] {
        var out: [KeyCode] = []
        while max(abs(x - from.x), abs(y - from.y)) >= step {
            let (dx, dy) = (x - from.x, y - from.y)
            out.append(Self.arrow(dx, dy))
            // Only the way it went starts over, so a slightly slanted swipe doesn't add up to the other direction.
            if abs(dx) >= abs(dy) { from = (from.x + (dx > 0 ? step : -step), y) } else { from = (x, from.y + (dy > 0 ? step : -step)) }
            hasMoved = true
        }
        return out
    }

    /// The finger was lifted.
    public mutating func end(x: Double, y: Double) -> KeyCode? {
        defer { self = SwipeSteps(step: step) }
        if hasMoved { return nil }
        return max(abs(x), abs(y)) < 12 ? .dpadCenter : Self.arrow(x, y)
    }

    private static func arrow(_ x: Double, _ y: Double) -> KeyCode {
        abs(x) >= abs(y) ? (x > 0 ? .dpadRight : .dpadLeft) : (y > 0 ? .dpadDown : .dpadUp)
    }
}
