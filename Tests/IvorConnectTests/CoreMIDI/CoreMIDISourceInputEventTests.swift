// © 2026 John Gary Pusey (see LICENSE.md)

@testable import IvorConnect
import IvorMIDI
import Testing
import XestiTools

struct CoreMIDISourceInputEventTests {
    private let time = ContinuousClock.now
}

// MARK: -

extension CoreMIDISourceInputEventTests {
    @Test
    func equality() {
        let event = CoreMIDISourceInput.Event(message: MIDIChannelMessage.noteOn(1, 60, 100), group: 1, time: time)

        #expect(event == CoreMIDISourceInput.Event(message: .noteOn(1, 60, 100), group: 1, time: time))
        #expect(event != CoreMIDISourceInput.Event(message: .noteOn(1, 61, 100), group: 1, time: time))
        #expect(event != CoreMIDISourceInput.Event(message: .noteOn(1, 60, 100), group: 2, time: time))
        #expect(event != CoreMIDISourceInput.Event(message: .noteOn(1, 60, 100), group: 1, time: time + .seconds(1)))
    }

    @Test
    func hashable() {
        let events: Set = [CoreMIDISourceInput.Event(message: MIDISystemMessage.start, group: 1, time: time),
                           CoreMIDISourceInput.Event(message: .start, group: 1, time: time),
                           CoreMIDISourceInput.Event(message: .stop, group: 1, time: time)]

        #expect(events.count == 2)
    }

    @Test
    func init_storesValues() {
        let event = CoreMIDISourceInput.Event(message: MIDISystemMessage.timingClock, group: 3, time: time)

        #expect(event.group == 3)
        #expect(event.message == .timingClock)
        #expect(event.time == time)
    }
}
