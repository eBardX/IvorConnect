// © 2026 John Gary Pusey (see LICENSE.md)

@testable import IvorConnect
import Testing

struct CoreMIDISourceInputListenersTests {
}

// MARK: -

extension CoreMIDISourceInputListenersTests {
    @Test
    func count_dropsWhenAStreamEnds() {
        let listeners = CoreMIDISourceInput.Listeners<Int>(bufferingPolicy: .unbounded)
        var stream: AsyncStream<Int>? = listeners.makeStream(retaining: nil)

        #expect(listeners.count == 1)

        stream = nil

        #expect(stream == nil)
        #expect(listeners.count == 0) // swiftlint:disable:this empty_count
    }

    @Test
    func count_initiallyZero() {
        #expect(CoreMIDISourceInput.Listeners<Int>(bufferingPolicy: .unbounded).count == 0) // swiftlint:disable:this empty_count
    }

    @Test
    func makeStream_followsTheBufferingPolicy() async {
        let listeners = CoreMIDISourceInput.Listeners<Int>(bufferingPolicy: .bufferingNewest(2))
        let stream = listeners.makeStream(retaining: nil)

        for element in 1...5 {
            listeners.yield(element)
        }

        var iterator = stream.makeAsyncIterator()

        #expect(await iterator.next() == 4)
        #expect(await iterator.next() == 5)
    }

    @Test
    func makeStream_retainsItsOwner() {
        let listeners = CoreMIDISourceInput.Listeners<Int>(bufferingPolicy: .unbounded)
        var owner: Counter? = Counter()
        weak let reference = owner
        var stream: AsyncStream<Int>? = listeners.makeStream(retaining: owner)

        owner = nil

        #expect(owner == nil)
        #expect(reference != nil)

        stream = nil

        #expect(stream == nil)
        #expect(reference == nil)
    }

    @Test
    func yield_everyListenerGetsEveryElement() async {
        let listeners = CoreMIDISourceInput.Listeners<Int>(bufferingPolicy: .unbounded)
        let streams = [listeners.makeStream(retaining: nil),
                       listeners.makeStream(retaining: nil)]

        listeners.yield(1)
        listeners.yield(2)

        for stream in streams {
            var iterator = stream.makeAsyncIterator()

            #expect(await iterator.next() == 1)
            #expect(await iterator.next() == 2)
        }
    }

    @Test
    func yield_withNoListeners() {
        let listeners = CoreMIDISourceInput.Listeners<Int>(bufferingPolicy: .unbounded)

        listeners.yield(1)

        #expect(listeners.count == 0) // swiftlint:disable:this empty_count
    }
}
