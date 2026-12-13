// © 2026 John Gary Pusey (see LICENSE.md)

@testable import IvorConnect
import IvorMIDI
import Testing
import XestiTools

// Most of these run without CoreMIDI, with replies delivered straight to a receiver.
struct MIDISysExExchangeTests {
    private let codec = TX81ZTuningCodec()
}

// MARK: -

extension MIDISysExExchangeTests {
    @Test
    func init_timeout() {
        #expect(makeExchange(timeout: .milliseconds(70)).timeout == .milliseconds(70))
    }

    @Test
    func replies_cancellationReturnsPromptly() async {
        let exchange = makeExchange(timeout: .seconds(30))
        let start = ContinuousClock.now
        let task = Task { await exchange.replies(to: []) { $0 } }

        task.cancel()

        #expect(await task.value.isEmpty)
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test
    func replies_collectsUntilTheTimeout() async throws {
        let first = try tx81zDump(onChannel: 1)
        let second = try tx81zDump(onChannel: 2)
        let exchange = makeExchange(timeout: .milliseconds(50)) { _ in [first, second] }
        let start = ContinuousClock.now
        let replies = await exchange.replies(to: [.tuneRequest]) { codec.tuning(from: $0) }

        #expect(replies.count == 2)
        #expect(ContinuousClock.now - start >= .milliseconds(50))
    }

    @Test
    func replies_filtersStrayMessages() async throws {
        let dump = try tx81zDump(onChannel: 1)
        let exchange = makeExchange { _ in [identityReply(deviceID: 5), dump, identityReply(deviceID: 6)] }
        let replies = await exchange.replies(to: [.tuneRequest]) { codec.tuning(from: $0) }

        #expect(replies.count == 1)
    }

    @Test
    func replies_keepsArrivalOrder() async {
        let exchange = makeExchange { _ in [identityReply(deviceID: 6), identityReply(deviceID: 5)] }
        let replies = await exchange.replies(to: [.tuneRequest]) { MIDIIdentityMessage($0)?.deviceID }

        #expect(replies == [6, 5])
    }

    @Test
    func replies_noReply() async {
        let exchange = makeExchange()

        #expect(await exchange.replies(to: [.tuneRequest]) { $0 }.isEmpty)
    }

    @Test
    func replies_noRequestsSendsNothing() async {
        let output = ReplyingOutput(deliver: { _ in }, replies: { _ in [] })
        let exchange = makeExchange(output: output)

        #expect(await exchange.replies(to: []) { $0 }.isEmpty)
        #expect(output.sentRequests.isEmpty)
    }

    @Test
    func replies_sendsRequestsInOrder() async {
        let output = ReplyingOutput(deliver: { _ in }, replies: { _ in [] })
        let exchange = makeExchange(output: output)
        let requests = codec.settingsRequestMessages(channel: 3)

        _ = await exchange.replies(to: requests) { $0 }

        #expect(requests.count == 2)
        #expect(output.sentRequests == requests)
    }

    @Test
    func replies_stopsAtTheLimit() async throws {
        let dump = try tx81zDump(onChannel: 1)
        let exchange = makeExchange(timeout: .seconds(30)) { _ in [dump, dump] }
        let start = ContinuousClock.now
        let replies = await exchange.replies(to: [.tuneRequest], limit: 1) { codec.tuning(from: $0) }

        #expect(replies.count == 1)
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test(.enabled(if: isCoreMIDIAvailable(), "This process can't reach the MIDI server"))
    func replies_throughCoreMIDI() async throws {
        let client = try CoreMIDIClient(name: uniqueMIDIName())
        let name = uniqueMIDIName()
        let source = try CoreMIDISourceOutput(client: client, name: name)
        let input = try await CoreMIDISourceInput(client: client,
                                                  source: waitForSource(named: name, in: client))
        let dump = try tx81zDump(onChannel: 1)
        let output = ReplyingOutput(deliver: { source.send(message: $0, at: .now) },
                                    replies: { _ in [dump] })
        let exchange = MIDISysExExchange(output: output,
                                         input: input,
                                         timeout: .milliseconds(500))
        let requests = try codec.requestMessages(slot: codec.defaultSlot, address: .channel(1))

        #expect(await exchange.replies(to: requests, limit: 1) { codec.tuning(from: $0) }.count == 1)
    }

    @Test
    func replies_zeroLimitSendsNothing() async {
        let output = ReplyingOutput(deliver: { _ in }, replies: { _ in [] })
        let exchange = makeExchange(timeout: .seconds(30), output: output)

        #expect(await exchange.replies(to: [.tuneRequest], limit: 0) { $0 }.isEmpty)
        #expect(output.sentRequests.isEmpty)
    }
}
