import Synchronization

/// Notices when something that Photos works on stands still. It may take as long as it likes, as long as it gets on.
final class Movement: Sendable {
    /// This clock stops while the device sleeps.
    private let last = Mutex(SuspendingClock().now)

    func moved() { last.withLock { $0 = SuspendingClock().now } }

    /// Returns once nothing has moved for that long.
    func standsStill(for limit: Duration) async {
        while true {
            let left = limit - last.withLock { $0 }.duration(to: SuspendingClock().now)
            if left <= .zero { return }
            guard (try? await Task.sleep(for: left, clock: .suspending)) != nil else { return }
        }
    }
}
