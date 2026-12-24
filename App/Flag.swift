import Synchronization

/// Raised on the main thread, and seen by the ones that listen.
nonisolated final class Flag: Sendable {
    private let state = Mutex((isSet: false, isDropped: false))

    var isSet: Bool { state.withLock { $0.isSet } }
    var isDropped: Bool { state.withLock { $0.isDropped } }
    func set() { state.withLock { $0.isSet = true } }
    func drop() { state.withLock { $0 = (true, true) } }
}
