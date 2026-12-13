// © 2026 John Gary Pusey (see LICENSE.md)

extension CoreMIDISourceInput {

    // MARK: Public Nested Types

    /// A message from a source, with the group it came in and the moment it
    /// arrived.
    public struct Event<Message: Sendable> {

        // MARK: Public Initializers

        /// Creates an `Event` instance with the provided values.
        ///
        /// - Parameter message:    The message.
        /// - Parameter group:      The Universal MIDI Packet group it came in,
        ///                         1–16.
        /// - Parameter time:       The moment it arrived.
        public init(message: Message,
                    group: Int,
                    time: ContinuousClock.Instant) {
            self.group = group
            self.message = message
            self.time = time
        }

        // MARK: Public Instance Properties

        /// The Universal MIDI Packet group the message came in, 1–16.
        ///
        /// A source that sends MIDI 1.0 uses group 1.
        public let group: Int

        /// The message.
        public let message: Message

        /// The moment the message arrived, from the timestamp CoreMIDI gave it.
        public let time: ContinuousClock.Instant
    }
}

// MARK: - Equatable

extension CoreMIDISourceInput.Event: Equatable where Message: Equatable {
}

// MARK: - Hashable

extension CoreMIDISourceInput.Event: Hashable where Message: Hashable {
}

// MARK: - Sendable

extension CoreMIDISourceInput.Event: Sendable {
}
