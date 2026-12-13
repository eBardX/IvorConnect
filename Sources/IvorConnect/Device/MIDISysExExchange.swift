// © 2026 John Gary Pusey (see LICENSE.md)

public import IvorMIDI

/// A tool that sends system exclusive requests to a pair of MIDI ports and
/// collects the replies.
///
/// ``replies(to:limit:accepting:)`` starts listening before it sends, so a fast
/// reply can’t be missed, and stops at its timeout, because a device that
/// doesn’t answer sends nothing to say so. Its `accepting` closure is a reply
/// filter as well as a decoder: a reply is kept only if the closure returns a
/// value, so a stray message from another device on the same input isn’t taken
/// for the answer.
///
/// ```swift
/// let exchange = MIDISysExExchange(output: output,
///                                  input: input)
/// let codec = TX81ZTuningCodec()
/// let requests = try codec.requestMessages(slot: codec.defaultSlot,
///                                          address: .channel(1))
/// let tunings = await exchange.replies(to: requests,
///                                      limit: 1) { codec.tuning(from: $0) }
/// ```
///
/// A reply that arrives after the timeout isn’t heard, but the next exchange on
/// the same input could take it for its own answer. Use a timeout longer than a
/// reply takes to arrive, and accept only replies that the request could cause.
public struct MIDISysExExchange {

    // MARK: Public Initializers

    /// Creates a `MIDISysExExchange` instance with the provided ports.
    ///
    /// - Parameter output:     The output that reaches the devices.
    /// - Parameter input:      The input that hears their replies.
    /// - Parameter timeout:    How long to wait for replies to each call.
    public init(output: any MIDIOutput,
                input: CoreMIDISourceInput,
                timeout: Duration = .milliseconds(500)) {
        self.init(output: output,
                  timeout: timeout) { input.sysExMessages }
    }

    // MARK: Public Instance Properties

    /// How long to wait for replies to each call.
    public let timeout: Duration

    // MARK: Internal Initializers

    // Lets tests supply replies without CoreMIDI. `makeMessages` must start listening before it returns.
    internal init(output: any MIDIOutput,
                  timeout: Duration,
                  makeMessages: @escaping @Sendable () -> AsyncStream<MIDISystemMessage>) {
        self.makeMessages = makeMessages
        self.output = output
        self.timeout = timeout
    }

    // MARK: Private Instance Properties

    private let makeMessages: @Sendable () -> AsyncStream<MIDISystemMessage>
    private let output: any MIDIOutput
}

// MARK: -

extension MIDISysExExchange {

    // MARK: Public Instance Methods

    /// Sends requests, and returns the replies that `accepting` accepts, in
    /// the order they arrived.
    ///
    /// The requests go out together, in order, as soon as the call starts
    /// listening. If a device must answer one request before it takes the
    /// next, make a call for each. Collecting stops once there are `limit`
    /// replies, when the timeout passes, or when the calling task is canceled;
    /// in each case the result holds the replies so far.
    ///
    /// - Parameter requests:   The messages to send, in order. With none, the
    ///                         call only listens.
    /// - Parameter limit:      The number of replies to stop at, or `nil` to
    ///                         collect replies until the timeout.
    /// - Parameter accepting:  A closure that decodes a message, or returns
    ///                         `nil` if it isn’t a reply to these requests.
    ///
    /// - Returns:  The accepted replies.
    public func replies<Reply: Sendable>(to requests: [MIDISystemMessage],
                                         limit: Int? = nil,
                                         accepting: @escaping @Sendable (MIDISystemMessage) -> Reply?) async -> [Reply] {
        guard limit.map({ $0 > 0 }) ?? true
        else { return [] }

        let messages = makeMessages()

        for request in requests {
            output.send(message: request,
                        at: .now)
        }

        return await withTaskGroup(of: [Reply]?.self) { group in
            group.addTask {
                var replies: [Reply] = []

                for await message in messages {
                    if let reply = accepting(message) {
                        replies.append(reply)
                    }

                    if replies.count == limit {
                        break
                    }
                }

                return replies
            }

            group.addTask {
                try? await Task.sleep(for: timeout)

                return nil
            }

            var replies: [Reply] = []

            // Cancelling the reader ends its stream, which leaves it with the replies so far.
            while let result = await group.next() {
                group.cancelAll()

                if let result {
                    replies = result
                }
            }

            return replies
        }
    }
}

// MARK: - Sendable

extension MIDISysExExchange: Sendable {
}
