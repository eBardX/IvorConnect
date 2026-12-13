// © 2026 John Gary Pusey (see LICENSE.md)

internal import Synchronization

extension CoreMIDISourceInput {

    // MARK: Internal Nested Types

    // The streams listening for one kind of message. Each stream gets every element yielded while it listens.
    internal final class Listeners<Element: Sendable> {

        // MARK: Internal Initializers

        internal init(bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy) {
            self.bufferingPolicy = bufferingPolicy
            self.continuations = Mutex([:])
            self.nextID = Atomic(0)
        }

        // MARK: Private Instance Properties

        private let bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy
        private let continuations: Mutex<[Int: AsyncStream<Element>.Continuation]>
        private let nextID: Atomic<Int>
    }
}

// MARK: -

extension CoreMIDISourceInput.Listeners {

    // MARK: Internal Instance Properties

    internal var count: Int {
        continuations.withLock { $0.count }
    }

    // MARK: Internal Instance Methods

    // A new stream, listening already. `owner` lives as long as the stream, so that the input can't go away while
    // something is waiting on it, even if nothing else refers to it.
    internal func makeStream(retaining owner: (any Sendable)?) -> AsyncStream<Element> {
        AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
            let id = nextID.wrappingAdd(1, ordering: .relaxed).newValue

            continuations.withLock { $0[id] = continuation }

            continuation.onTermination = { [self] _ in
                withExtendedLifetime(owner) {
                    _ = continuations.withLock { $0.removeValue(forKey: id) }
                }
            }
        }
    }

    internal func yield(_ element: Element) {
        for continuation in continuations.withLock({ Array($0.values) }) {
            continuation.yield(element)
        }
    }
}

// MARK: - Sendable

extension CoreMIDISourceInput.Listeners: Sendable {
}
