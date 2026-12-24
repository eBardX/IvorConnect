// © 2026 John Gary Pusey (see LICENSE.md)

internal import CoreMIDI
internal import IvorMIDI
internal import IvorMIDI2
internal import Synchronization

extension CoreMIDISourceInput {

    // MARK: Internal Nested Types

    // Reassembles what a source sends, and hands each complete system exclusive, channel, real-time or sync message to
    // every stream listening for its kind. It is separate from the input because CoreMIDI's receive block has to capture it
    // before the input is fully initialized, and it needs no CoreMIDI connection, so it can be tested without one.
    internal final class Receiver {

        // MARK: Internal Initializers

        internal init() {
            var timebase = mach_timebase_info_data_t()

            mach_timebase_info(&timebase)

            self.channelListeners = Listeners(bufferingPolicy: .unbounded)
            self.reader = Mutex(MIDI2MessageReader())
            self.realTimeListeners = Listeners(bufferingPolicy: .unbounded)
            self.syncListeners = Listeners(bufferingPolicy: .unbounded)
            self.sysExListeners = Listeners(bufferingPolicy: .bufferingNewest(64))
            self.timebase = timebase
        }

        // MARK: Private Instance Properties

        private let channelListeners: Listeners<Event<MIDIChannelMessage>>
        private let reader: Mutex<MIDI2MessageReader>
        private let realTimeListeners: Listeners<Event<MIDISystemMessage>>
        private let syncListeners: Listeners<Event<MIDISystemMessage>>
        private let sysExListeners: Listeners<MIDISystemMessage>
        private let timebase: mach_timebase_info_data_t
    }
}

// MARK: -

extension CoreMIDISourceInput.Receiver {

    // MARK: Internal Type Methods

    // The moment of a CoreMIDI timestamp, measured back (or on) from `now`, which is the same moment as `hostTimeNow`.
    // A timestamp of 0 means “now”.
    internal static func time(of timeStamp: MIDITimeStamp,
                              hostTimeNow: UInt64,
                              now: ContinuousClock.Instant,
                              timebase: mach_timebase_info_data_t) -> ContinuousClock.Instant {
        guard timeStamp != 0
        else { return now }

        let ticks = timeStamp > hostTimeNow ? timeStamp - hostTimeNow : hostTimeNow - timeStamp
        let nanoseconds = Double(ticks) * Double(timebase.numer) / Double(max(timebase.denom, 1))
        let duration = Duration.nanoseconds(Int64(nanoseconds))

        return timeStamp > hostTimeNow ? now + duration : now - duration
    }

    // MARK: Internal Instance Properties

    internal var listenerCount: Int {
        channelListeners.count + realTimeListeners.count + syncListeners.count + sysExListeners.count
    }

    // MARK: Internal Instance Methods

    internal func makeChannelStream(retaining owner: (any Sendable)? = nil) -> AsyncStream<CoreMIDISourceInput.Event<MIDIChannelMessage>> {
        channelListeners.makeStream(retaining: owner)
    }

    internal func makeRealTimeStream(retaining owner: (any Sendable)? = nil) -> AsyncStream<CoreMIDISourceInput.Event<MIDISystemMessage>> {
        realTimeListeners.makeStream(retaining: owner)
    }

    internal func makeSyncStream(retaining owner: (any Sendable)? = nil) -> AsyncStream<CoreMIDISourceInput.Event<MIDISystemMessage>> {
        syncListeners.makeStream(retaining: owner)
    }

    internal func makeSysExStream(retaining owner: (any Sendable)? = nil) -> AsyncStream<MIDISystemMessage> {
        sysExListeners.makeStream(retaining: owner)
    }

    internal func receive(_ list: UnsafePointer<MIDIEventList>) {
        let hostTimeNow = mach_absolute_time()
        let now = ContinuousClock.now

        for packet in list.unsafeSequence() {
            receive(words: packet.words(),
                    at: Self.time(of: packet.pointee.timeStamp,
                                  hostTimeNow: hostTimeNow,
                                  now: now,
                                  timebase: timebase))
        }
    }

    internal func receive(words: some Sequence<UInt32>,
                          at time: ContinuousClock.Instant = .now) {
        let messages = reader.withLock { $0.read(words: words) }

        for message in messages {
            switch message {
            case let .midi1ChannelVoice(channelMessage, group):
                channelListeners.yield(CoreMIDISourceInput.Event(message: channelMessage,
                                                                 group: Int(group.uintValue),
                                                                 time: time))

            case let .system(systemMessage, group):
                _yield(systemMessage,
                       group: Int(group.uintValue),
                       at: time)

            default:
                continue
            }
        }
    }

    // Drops anything left over from a message that didn't finish.
    internal func reset() {
        reader.withLock { $0 = MIDI2MessageReader() }
    }

    // MARK: Private Type Methods

    private static func _isRealTime(_ message: MIDISystemMessage) -> Bool {
        switch message {
        case .activeSensing,
             .continue,
             .start,
             .stop,
             .systemReset,
             .timingClock:
            true

        default:
            false
        }
    }

    private static func _isSync(_ message: MIDISystemMessage) -> Bool {
        switch message {
        case .continue,
             .songPosition,
             .start,
             .stop,
             .timingClock:
            true

        default:
            false
        }
    }

    // MARK: Private Instance Methods

    private func _yield(_ message: MIDISystemMessage,
                        group: Int,
                        at time: ContinuousClock.Instant) {
        if case .systemExclusive = message {
            sysExListeners.yield(message)

            return
        }

        let event = CoreMIDISourceInput.Event(message: message,
                                              group: group,
                                              time: time)

        if Self._isRealTime(message) {
            realTimeListeners.yield(event)
        }

        if Self._isSync(message) {
            syncListeners.yield(event)
        }
    }
}

// MARK: - Sendable

extension CoreMIDISourceInput.Receiver: Sendable {
}
