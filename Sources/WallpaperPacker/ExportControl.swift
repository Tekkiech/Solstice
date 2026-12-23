import Foundation

/// Lets another thread stop or pause an export. The export asks between tiles, so it reacts within a
/// few hundredths of a second.
public final class ExportControl: @unchecked Sendable {
    private let condition = NSCondition()
    private var cancelled = false
    private var paused = false

    public init() {}

    public var isCancelled: Bool { condition.withLock { cancelled } }

    public func cancel() { change { cancelled = true } }
    /// The export stops at the next tile and waits, for example while the Mac sleeps.
    public func pause() { change { paused = true } }
    public func resume() { change { paused = false } }

    /// Returns once the export may go on: true if it should stop instead.
    func shouldStop() -> Bool {
        condition.withLock {
            while paused && !cancelled { condition.wait() }
            return cancelled
        }
    }

    private func change(_ body: () -> Void) {
        condition.withLock {
            body()
            condition.broadcast()
        }
    }
}
