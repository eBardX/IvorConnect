// © 2026 John Gary Pusey (see LICENSE.md)

import CoreMIDI
@testable import IvorConnect
import IvorMIDI
import IvorMIDI2
import Testing
import XestiTools

// Everything here runs without CoreMIDI.
struct CoreMIDISourceInputReceiverTests {
    private let dump = MIDISystemMessage.systemExclusive((0..<40).map { UInt8($0) } + [0xf7])
    private let noteOn: UInt32 = 0x20903c64
    private let other = MIDISystemMessage.systemExclusive([0x7d, 0x01, 0xf7])
    private let timingClock: UInt32 = 0x10f80000
}

// MARK: -

extension CoreMIDISourceInputReceiverTests {
    @Test
    func listenerCount_countsEveryKind() {
        let receiver = CoreMIDISourceInput.Receiver()
        let streams = (receiver.makeSysExStream(), receiver.makeChannelStream(), receiver.makeRealTimeStream(), receiver.makeSyncStream())

        #expect(receiver.listenerCount == 4)

        withExtendedLifetime(streams) {
        }
    }

    @Test
    func listenerCount_dropsWhenAStreamEnds() {
        let receiver = CoreMIDISourceInput.Receiver()
        var stream: AsyncStream<MIDISystemMessage>? = receiver.makeSysExStream()

        #expect(receiver.listenerCount == 1)

        stream = nil

        #expect(stream == nil)
        #expect(receiver.listenerCount == 0)
    }

    @Test
    func listenerCount_dropsWhenTheReadingTaskIsCancelled() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()
        let task = Task {
            for await _ in stream {
            }
        }

        task.cancel()

        await task.value

        #expect(receiver.listenerCount == 0)
    }

    @Test
    func makeChannelStream_keepsEveryMessage() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeChannelStream()

        for index in 0..<200 {
            receiver.receive(words: [0x20900064 | UInt32(index % 128) << 8])
        }

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next()?.message == .noteOn(1, 0, 100))
    }

    @Test
    func makeSysExStream_keepsTheNewest64() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()

        for index in 0..<70 {
            receiver.receive(words: sysExWords(.systemExclusive([0x7d, UInt8(index), 0xf7])))
        }

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == .systemExclusive([0x7d, 6, 0xf7]))
    }

    @Test
    func makeSysExStream_listensAtOnce() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()

        receiver.receive(words: sysExWords(dump))

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == dump)
    }

    @Test
    func makeSysExStream_retainsItsOwner() {
        let receiver = CoreMIDISourceInput.Receiver()
        var owner: RecordingOutput? = RecordingOutput()
        weak let reference = owner
        var stream: AsyncStream<MIDISystemMessage>? = receiver.makeSysExStream(retaining: owner)

        owner = nil

        #expect(owner == nil)
        #expect(reference != nil)

        stream = nil

        #expect(stream == nil)
        #expect(reference == nil)
    }

    @Test
    func receive_afterAnInterruptedMessage() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()
        let words = sysExWords(dump)

        receiver.receive(words: words.prefix(4))
        receiver.receive(words: [noteOn])
        receiver.receive(words: sysExWords(other))

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == other)
    }

    @Test
    func receive_channelMessage() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeChannelStream()
        let time = ContinuousClock.now.advanced(by: .seconds(-1))

        receiver.receive(words: [noteOn], at: time)

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == CoreMIDISourceInput.Event(message: .noteOn(1, 60, 100), group: 1, time: time))
    }

    @Test
    func receive_channelMessageGroup() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeChannelStream()

        receiver.receive(words: [0x22b00740])

        var iterator = stream.makeAsyncIterator()
        let event = await iterator.next()

        #expect(event?.message == .controlChange(1, 7, 64))
        #expect(event?.group == 3)
    }

    @Test
    func receive_dropsEverythingButSystemExclusive() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()

        receiver.receive(words: [noteOn, timingClock])
        receiver.receive(words: sysExWords(other))

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == other)
    }

    @Test
    func receive_eachKindToItsOwnStreams() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let channel = receiver.makeChannelStream()
        let realTime = receiver.makeRealTimeStream()

        receiver.receive(words: sysExWords(other))
        receiver.receive(words: [timingClock, noteOn])

        var channelIterator = channel.makeAsyncIterator()
        var realTimeIterator = realTime.makeAsyncIterator()

        #expect(await channelIterator.next()?.message == .noteOn(1, 60, 100))
        #expect(await realTimeIterator.next()?.message == .timingClock)
    }

    @Test
    func receive_everyListenerGetsEveryMessage() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let first = receiver.makeSysExStream()
        let second = receiver.makeSysExStream()

        receiver.receive(words: sysExWords(dump))

        var firstIterator = first.makeAsyncIterator()
        var secondIterator = second.makeAsyncIterator()

        #expect(await firstIterator.next() == dump)
        #expect(await secondIterator.next() == dump)
    }

    @Test
    func receive_realTimeMayInterleave() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()
        let words = sysExWords(dump)

        let realTime = receiver.makeRealTimeStream()

        receiver.receive(words: words.prefix(2))
        receiver.receive(words: [timingClock])
        receiver.receive(words: words.dropFirst(2))

        var iterator = stream.makeAsyncIterator()
        var realTimeIterator = realTime.makeAsyncIterator()

        #expect(await iterator.next() == dump)
        #expect(await realTimeIterator.next()?.message == .timingClock)
    }

    @Test
    func receive_realTimeMessagesOnly() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeRealTimeStream()
        let tuneRequest: UInt32 = 0x10f60000
        let songPosition: UInt32 = 0x10f20010
        let realTime: [UInt32] = [0x10fa0000, 0x10fb0000, 0x10fc0000, 0x10fe0000, 0x10ff0000]

        receiver.receive(words: [tuneRequest, songPosition] + realTime)

        var iterator = stream.makeAsyncIterator()
        var messages: [MIDISystemMessage] = []

        for _ in realTime {
            if let event = await iterator.next() {
                messages.append(event.message)
            }
        }

        #expect(messages == [.start, .continue, .stop, .activeSensing, .systemReset])
    }

    @Test(arguments: [1, 2, 3, 5, 7])
    func receive_splitAcrossCallbacks(wordsPerCallback: Int) async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()
        let words = sysExWords(dump)

        for start in stride(from: 0, to: words.count, by: wordsPerCallback) {
            receiver.receive(words: words[start..<min(start + wordsPerCallback, words.count)])
        }

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == dump)
    }

    @Test
    func receive_syncMessages_stayInOrder() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSyncStream()
        let tuneRequest: UInt32 = 0x10f60000
        let activeSensing: UInt32 = 0x10fe0000

        receiver.receive(words: [0x10fc0000, tuneRequest, 0x10f21000, activeSensing, 0x10fb0000, timingClock, noteOn, 0x10fa0000])

        var iterator = stream.makeAsyncIterator()
        var messages: [MIDISystemMessage] = []

        for _ in 0..<5 {
            if let event = await iterator.next() {
                messages.append(event.message)
            }
        }

        #expect(messages == [.stop, .songPosition(16), .continue, .timingClock, .start])
    }

    @Test
    func reset_dropsAnUnfinishedMessage() async {
        let receiver = CoreMIDISourceInput.Receiver()
        let stream = receiver.makeSysExStream()
        let words = sysExWords(dump)

        receiver.receive(words: words.prefix(4))
        receiver.reset()
        receiver.receive(words: sysExWords(other))

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == other)
    }

    @Test
    func time_ofATimestamp() {
        let now = ContinuousClock.now
        let timebase = mach_timebase_info_data_t(numer: 125, denom: 3)

        // 24,000 ticks of 125/3 ns are 1 ms.
        #expect(CoreMIDISourceInput.Receiver.time(of: 976_000, hostTimeNow: 1_000_000, now: now, timebase: timebase)
                == now - .milliseconds(1))
        #expect(CoreMIDISourceInput.Receiver.time(of: 1_024_000, hostTimeNow: 1_000_000, now: now, timebase: timebase)
                == now + .milliseconds(1))
        #expect(CoreMIDISourceInput.Receiver.time(of: 1_000_000, hostTimeNow: 1_000_000, now: now, timebase: timebase) == now)
    }

    @Test
    func time_ofZeroIsNow() {
        let now = ContinuousClock.now
        let timebase = mach_timebase_info_data_t(numer: 1, denom: 1)

        #expect(CoreMIDISourceInput.Receiver.time(of: 0, hostTimeNow: 5_000, now: now, timebase: timebase) == now)
    }
}
