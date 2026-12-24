// © 2026 John Gary Pusey (see LICENSE.md)

// One suite covers one source file, however long that makes it.
// swiftlint:disable file_length

@testable import IvorConnect
import IvorMIDI
import Testing
import XestiTools

struct MIDISequencePlayerStateTests {
}

// MARK: -

extension MIDISequencePlayerStateTests {
    @Test
    func position_followsClockWhilePlaying() {
        var state = makeState(output: RecordingOutput())
        let start = ContinuousClock.now

        #expect(state.position(at: start) == .zero)

        state.start(from: .seconds(1),
                    at: start)

        #expect(state.position(at: start.advanced(by: .milliseconds(500))) == .milliseconds(1_500))

        state.stop(at: start.advanced(by: .seconds(1)))

        #expect(state.position(at: start.advanced(by: .seconds(5))) == .seconds(2))
    }

    @Test
    func position_staysPutWhileDumpsAreResent() {
        var state = stateWithDumps(output: RecordingOutput())
        let start = ContinuousClock.now

        state.start(from: .seconds(10), at: start)

        #expect(state.position(at: start) == .seconds(10))
        #expect(state.position(at: start.advanced(by: .microseconds(1))) == .seconds(10))
        #expect(state.position(at: musicStart(after: start, dumps: 3)) == .seconds(10))
        #expect(state.position(at: musicStart(after: start, dumps: 3).advanced(by: .seconds(1))) == .seconds(11))
    }

    @Test
    func position_truncatesToWholeMicroseconds() {
        var state = makeState(output: RecordingOutput())
        let start = ContinuousClock.now

        state.start(from: .zero,
                    at: start)

        #expect(state.position(at: start.advanced(by: .nanoseconds(1_999))) == .microseconds(1))
        #expect(state.position(at: start.advanced(by: .seconds(-1))) == .zero)
    }

    @Test
    func resendChannelSettings_atAnotherRate_usesThePositionReached() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        let output = RecordingOutput()
        let sequence = MIDISequence(events: [sequenceEvent(0, .programChange(1, 1)),
                                             sequenceEvent(3, .programChange(1, 2))])
        var state = makeState(sequence, output: output)

        state.setRate(2, at: start)
        state.start(from: .zero, at: start)
        state.resendChannelSettings(on: [1], at: instant(1, after: start))

        #expect(output.sent.last?.message == .programChange(1, 1))

        state.resendChannelSettings(on: [1], at: instant(2, after: start))

        #expect(output.sent.last?.message == .programChange(1, 2))
    }

    @Test
    func resendChannelSettings_sendsDumpsForThoseChannels() {
        let output = RecordingOutput()
        var state = stateWithDumps(output: output)
        let start = ContinuousClock.now

        state.start(from: .seconds(10), at: start)

        let before = output.sentSystem.count

        state.resendChannelSettings(on: [2],
                                    at: musicStart(after: start, dumps: 3).advanced(by: .seconds(1)))

        #expect(output.sentSystem.dropFirst(before).map(\.message) == [Dumps.second])
    }

    @Test
    func resendChannelSettings_sendsSettingsReachedByNow() {
        let output = RecordingOutput()
        var state = makeState(output: output)
        let start = ContinuousClock.now

        state.start(from: .seconds(1),
                    at: start)

        let resent = start.advanced(by: .seconds(1))

        state.resendChannelSettings(on: [1],
                                    at: resent)

        #expect(output.sent.last?.message == .programChange(1, 1))
        #expect(output.sent.last?.time == resent)
    }

    @Test
    func resendChannelSettings_sendsVolumesOfThoseChannels() {
        let output = RecordingOutput()
        var state = makeState(output: output)
        let start = ContinuousClock.now

        state.setVolumes([1: 64, 2: 32],
                         at: start)
        state.start(from: .seconds(1),
                    at: start)
        state.resendChannelSettings(on: [2],
                                    at: start)

        #expect(output.sent.last?.message == .controlChange(2, .channelVolumeMSB, 32))
    }

    @Test
    func sendDueEvents_channelEventAfterSystemEvent() {
        let output = RecordingOutput()
        let events = [MIDISequence.Event(time: .seconds(1), message: .noteOn(1, 60, 100))]
        let systemEvents = [MIDISequence.SystemEvent(time: .seconds(2), message: Dumps.first)]
        var state = MIDISequencePlayer.State(sequence: MIDISequence(events: events, systemEvents: systemEvents),
                                             router: MIDIRouter(outputs: [output]))
        let start = ContinuousClock.now

        state.start(from: .zero, at: start)

        let next = state.sendDueEvents(now: start.advanced(by: .seconds(1)), scheduleAhead: .zero)

        #expect(output.sent.map(\.message) == [.noteOn(1, 60, 100)])
        #expect(output.sentSystem.isEmpty)
        #expect(next == start.advanced(by: .seconds(2)))
    }

    @Test
    func sendDueEvents_mutedTrack_dropsItsNotes_only() {
        let output = RecordingOutput()
        var state = makeTrackedState(output: output)
        let start = ContinuousClock.now

        state.setMutedTracks([1],
                             at: start)
        state.start(from: .zero,
                    at: start)

        _ = state.sendDueEvents(now: start.advanced(by: .seconds(10)),
                                scheduleAhead: .zero)

        #expect(output.sent.map(\.message) == [.programChange(1, 1),
                                               .noteOn(1, 60, 100),
                                               .noteOff(1, 60, 0)])
    }

    @Test
    func sendDueEvents_mutedTrack_sendsItsOtherMessages() {
        let output = RecordingOutput()
        let sequence = MIDISequence(events: [MIDISequence.Event(time: .zero, message: .controlChange(1, .sustain, 127), track: 1),
                                             MIDISequence.Event(time: .zero, message: .noteOn(1, 60, 100), track: 1)])
        var state = makeState(sequence, output: output)
        let start = ContinuousClock.now

        state.setMutedTracks([1], at: start)
        state.start(from: .zero, at: start)

        _ = state.sendDueEvents(now: start, scheduleAhead: .zero)

        #expect(output.sent.map(\.message) == [.controlChange(1, .sustain, 127)])
    }

    @Test
    func sendDueEvents_mutingLeavesSystemEventsAlone() {
        let output = RecordingOutput()
        let events = [MIDISequence.Event(time: .zero, message: .noteOn(1, 60, 100), track: 0)]
        let systemEvents = [MIDISequence.SystemEvent(time: .zero, message: Dumps.first)]
        var state = MIDISequencePlayer.State(sequence: MIDISequence(events: events, systemEvents: systemEvents),
                                             router: MIDIRouter(outputs: [output]))
        let start = ContinuousClock.now

        state.start(from: .zero, at: start)
        state.setMutedTracks([0], at: start)

        _ = state.sendDueEvents(now: start, scheduleAhead: .zero)

        #expect(output.sent.isEmpty)
        #expect(output.sentSystem.map(\.message) == [Dumps.first])
    }

    @Test
    func sendDueEvents_noteStartedTwiceOnATrack_isLetGoOfTwice() {
        let output = RecordingOutput()
        let sequence = MIDISequence(events: [MIDISequence.Event(time: .zero, message: .noteOn(1, 60, 100), track: 0),
                                             MIDISequence.Event(time: .seconds(1), message: .noteOn(1, 60, 90), track: 0),
                                             MIDISequence.Event(time: .seconds(2), message: .noteOff(1, 60, 0), track: 0),
                                             MIDISequence.Event(time: .seconds(3), message: .noteOff(1, 60, 0), track: 0)])
        var state = makeState(sequence, output: output)
        let start = ContinuousClock.now

        state.start(from: .zero, at: start)

        _ = state.sendDueEvents(now: instant(10, after: start), scheduleAhead: .zero)

        #expect(output.sent.map(\.message) == sequence.events.map(\.message))
    }

    @Test
    func sendDueEvents_routesByChannel() {
        let first = RecordingOutput()
        let second = RecordingOutput()
        let systemEvents = [MIDISequence.SystemEvent(time: .zero, message: Dumps.first, channel: 2),
                            MIDISequence.SystemEvent(time: .zero, message: Dumps.second)]
        var state = MIDISequencePlayer.State(sequence: MIDISequence(events: [], systemEvents: systemEvents),
                                             router: MIDIRouter(channelOutputs: [first, second, first]))
        let start = ContinuousClock.now

        state.start(from: .zero, at: start)

        _ = state.sendDueEvents(now: start, scheduleAhead: .zero)

        #expect(first.sentSystem.map(\.message) == [Dumps.second])
        #expect(second.sentSystem.map(\.message) == [Dumps.first, Dumps.second])
    }

    @Test
    func sendDueEvents_sendsOnlyWhatIsDue_atItsOwnTime() {
        let output = RecordingOutput()
        var state = makeState(output: output)
        let start = ContinuousClock.now.advanced(by: .seconds(60))

        state.start(from: .zero,
                    at: start)

        let wake = state.sendDueEvents(now: start,
                                       scheduleAhead: .milliseconds(20))

        //
        // The program change and the first note-on, both due at the start.
        //
        #expect(output.sent.map(\.message) == [.programChange(1, 1), .noteOn(1, 60, 100)])
        #expect(output.sent.allSatisfy { $0.time == start })
        #expect(wake == start.advanced(by: .seconds(1)) - .milliseconds(20))

        _ = state.sendDueEvents(now: start.advanced(by: .seconds(3)),
                                scheduleAhead: .milliseconds(20))

        #expect(output.sent.map(\.message).suffix(3) == [.noteOff(1, 60, 0),
                                                         .noteOn(1, 62, 100),
                                                         .noteOff(1, 62, 0)])
        #expect(output.sent.last?.time == start.advanced(by: .seconds(3)))
    }

    @Test
    func sendDueEvents_stampsExactTimes() {
        let output = RecordingOutput()
        var state = MIDISequencePlayer.State(sequence: MIDISequence(events: [.init(time: .microseconds(29_381_986),
                                                                                   message: .noteOn(1, 78, 100)),
                                                                             .init(time: .microseconds(30_686_334),
                                                                                   message: .noteOff(1, 78, 0))]),
                                             router: MIDIRouter(outputs: [output]))
        let start = ContinuousClock.now.advanced(by: .seconds(60))

        state.start(from: .zero,
                    at: start)

        _ = state.sendDueEvents(now: start.advanced(by: .seconds(31)),
                                scheduleAhead: .milliseconds(20))

        #expect(output.sent.map(\.time) == [start + .microseconds(29_381_986),
                                            start + .microseconds(30_686_334)])
    }

    @Test
    func sendDueEvents_systemEventGoesFirstAtEqualTimes() {
        let output = OrderRecordingOutput()
        let events = [MIDISequence.Event(time: .seconds(1), message: .noteOn(1, 60, 100))]
        let systemEvents = [MIDISequence.SystemEvent(time: .seconds(1), message: Dumps.first)]
        var state = MIDISequencePlayer.State(sequence: MIDISequence(events: events, systemEvents: systemEvents),
                                             router: MIDIRouter(outputs: [output]))
        let start = ContinuousClock.now

        state.start(from: .zero, at: start)

        _ = state.sendDueEvents(now: start.advanced(by: .seconds(2)), scheduleAhead: .zero)

        #expect(output.kinds == ["system", "channel"])
    }

    @Test
    func sendDueEvents_systemEventsStampedWithExactTimes() {
        let output = RecordingOutput()
        let systemEvents = [MIDISequence.SystemEvent(time: .seconds(1), message: Dumps.first)]
        var state = MIDISequencePlayer.State(sequence: MIDISequence(events: [], systemEvents: systemEvents),
                                             router: MIDIRouter(outputs: [output]))
        let start = ContinuousClock.now

        state.start(from: .zero, at: start)

        let next = state.sendDueEvents(now: start, scheduleAhead: .milliseconds(100))

        #expect(output.sentSystem.isEmpty)
        #expect(next == start.advanced(by: .milliseconds(900)))

        _ = state.sendDueEvents(now: next, scheduleAhead: .milliseconds(100))

        #expect(output.sentSystem.map(\.time) == [start.advanced(by: .seconds(1))])
    }

    @Test
    func setMutedTracks_leavesKeyHeldByAnotherTrack() {
        let output = RecordingOutput()
        let sequence = MIDISequence(events: [MIDISequence.Event(time: .zero, message: .noteOn(1, 60, 100), track: 0),
                                             MIDISequence.Event(time: .zero, message: .noteOn(1, 60, 90), track: 1),
                                             MIDISequence.Event(time: .seconds(1), message: .noteOff(1, 60, 0), track: 0),
                                             MIDISequence.Event(time: .seconds(1), message: .noteOff(1, 60, 0), track: 1)])
        var state = MIDISequencePlayer.State(sequence: sequence,
                                             router: MIDIRouter(outputs: [output]))
        let start = ContinuousClock.now

        state.start(from: .zero,
                    at: start)

        _ = state.sendDueEvents(now: start,
                                scheduleAhead: .zero)

        state.setMutedTracks([1],
                             at: start)

        #expect(output.sent.map(\.message) == [.noteOn(1, 60, 100), .noteOn(1, 60, 90)])

        // Muting the other track too leaves no one holding it.
        state.setMutedTracks([0, 1],
                             at: start)

        #expect(output.sent.last?.message == .noteOff(1, 60, 0))
    }

    @Test
    func setMutedTracks_letsGoOfSoundingNotes() {
        let output = RecordingOutput()
        var state = makeTrackedState(output: output)
        let start = ContinuousClock.now

        state.start(from: .zero,
                    at: start)

        _ = state.sendDueEvents(now: start.advanced(by: .milliseconds(500)),
                                scheduleAhead: .zero)

        state.setMutedTracks([1],
                             at: start.advanced(by: .milliseconds(500)))

        #expect(output.sent.last?.message == .noteOff(1, 62, 0))

        // The track's own note-off has nothing left to let go of.
        _ = state.sendDueEvents(now: start.advanced(by: .seconds(10)),
                                scheduleAhead: .zero)

        #expect(output.sent.filter { $0.message == .noteOff(1, 62, 0) }.count == 1)
    }

    @Test
    func setMutedTracks_unmuting_leavesNoteStartedWhileMutedSilent() {
        let output = RecordingOutput()
        var state = makeTrackedState(output: output)
        let start = ContinuousClock.now

        state.setMutedTracks([1],
                             at: start)
        state.start(from: .zero,
                    at: start)

        _ = state.sendDueEvents(now: start.advanced(by: .milliseconds(500)),
                                scheduleAhead: .zero)

        state.setMutedTracks([],
                             at: start.advanced(by: .milliseconds(500)))

        _ = state.sendDueEvents(now: start.advanced(by: .seconds(10)),
                                scheduleAhead: .zero)

        #expect(!output.sent.contains { $0.message == .noteOn(1, 62, 100) })
        #expect(!output.sent.contains { $0.message == .noteOff(1, 62, 0) })
    }

    @Test(arguments: [0.5, 1, 2])
    func setRate_beforeStarting_scalesTheTimeOfEveryEvent(rate: Double) {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        let output = RecordingOutput()
        var state = makeState(Fixtures.twoNotes, output: output)

        state.setRate(rate, at: start)
        state.start(from: .zero, at: start)

        _ = state.sendDueEvents(now: instant(10, after: start), scheduleAhead: .zero)

        #expect(output.sent.map(\.time) == [0, 0, 1, 2, 3].map { instant($0 / rate, after: start) })
        #expect(state.position(at: instant(1, after: start)) == .seconds(rate))
    }

    @Test
    func setRate_isKeptAfterStopping() {
        var state = makeState(output: RecordingOutput())
        let start = ContinuousClock.now

        state.setRate(2, at: start)
        state.start(from: .zero, at: start)
        state.stop(at: instant(1, after: start))

        #expect(state.position(at: instant(5, after: start)) == .seconds(2))

        state.start(from: .zero, at: instant(5, after: start))

        #expect(state.position(at: instant(6, after: start)) == .seconds(2))
    }

    @Test
    func setRate_midwayThroughANote_losesAndRepeatsNothing() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        let output = RecordingOutput()
        var state = makeState(Fixtures.twoNotes, output: output)

        state.start(from: .zero, at: start)

        _ = state.sendDueEvents(now: instant(0.5, after: start), scheduleAhead: .milliseconds(20))

        state.setRate(2, at: instant(0.5, after: start))

        #expect(state.position(at: instant(0.5, after: start)) == .milliseconds(500))
        #expect(state.position(at: instant(1, after: start)) == .milliseconds(1_500))

        let wake = state.sendDueEvents(now: instant(0.5, after: start), scheduleAhead: .milliseconds(20))

        #expect(wake == instant(0.75, after: start) - .milliseconds(20))

        _ = state.sendDueEvents(now: instant(10, after: start), scheduleAhead: .milliseconds(20))

        #expect(output.sent.map(\.message) == Fixtures.twoNotes.events.map(\.message))
        #expect(output.sent.map(\.time) == [0, 0, 0.75, 1.25, 1.75].map { instant($0, after: start) })
    }

    @Test
    func setRate_muting_stillLetsGoOfSoundingNotes() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        let output = RecordingOutput()
        var state = makeState(Fixtures.trackedNotes, output: output)

        state.setRate(2, at: start)
        state.start(from: .zero, at: start)

        _ = state.sendDueEvents(now: instant(0.25, after: start), scheduleAhead: .zero)

        state.setMutedTracks([1], at: instant(0.25, after: start))

        #expect(output.sent.last?.message == .noteOff(1, 62, 0))

        _ = state.sendDueEvents(now: instant(10, after: start), scheduleAhead: .zero)

        #expect(output.sent.filter { $0.message == .noteOff(1, 62, 0) }.count == 1)
        #expect(output.sent.last?.message == .noteOff(1, 60, 0))
        #expect(output.sent.last?.time == instant(0.5, after: start))
    }

    @Test
    func setRate_whileStopped_keepsThePosition() {
        var state = makeState(output: RecordingOutput())
        let start = ContinuousClock.now

        state.start(from: .seconds(1), at: start)
        state.stop(at: instant(1, after: start))
        state.setRate(2, at: instant(2, after: start))

        #expect(state.position(at: instant(3, after: start)) == .seconds(2))
    }

    @Test
    func setRate_whileWaitingToStart_keepsTheStart() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        let output = RecordingOutput()
        var state = makeState(Fixtures.twoNotes, output: output)

        state.start(from: .seconds(1), at: start, musicTime: instant(2, after: start))
        state.setRate(2, at: instant(1, after: start))

        #expect(state.position(at: instant(1.5, after: start)) == .seconds(1))
        #expect(state.position(at: instant(2.5, after: start)) == .seconds(2))
    }

    @Test
    func setVolumes_sendsOnlyWhatChanges() {
        let output = RecordingOutput()
        var state = makeState(output: output)
        let now = ContinuousClock.now

        state.setVolumes([1: 100, 2: 90],
                         at: now)
        state.setVolumes([1: 100, 2: 80],
                         at: now)

        #expect(output.sent.map(\.message) == [.controlChange(1, .channelVolumeMSB, 100),
                                               .controlChange(2, .channelVolumeMSB, 90),
                                               .controlChange(2, .channelVolumeMSB, 80)])
    }

    @Test
    func start_atALaterTime_sendsSettingsFirst() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        let output = RecordingOutput()
        var state = makeState(Fixtures.twoNotes, output: output)

        state.setVolumes([1: 64], at: start)

        #expect(state.start(from: .milliseconds(1_500), at: start, musicTime: instant(2, after: start)) == instant(2, after: start))

        let next = state.sendDueEvents(now: start, scheduleAhead: .milliseconds(20))

        #expect(output.sent.map(\.message) == [.controlChange(1, .channelVolumeMSB, 64),
                                               .programChange(1, 1),
                                               .controlChange(1, .channelVolumeMSB, 64)])
        #expect(output.sent.allSatisfy { $0.time == start })
        #expect(next == instant(2.5, after: start) - .milliseconds(20))

        _ = state.sendDueEvents(now: instant(2.5, after: start), scheduleAhead: .zero)

        #expect(output.sent.last?.message == .noteOn(1, 62, 100))
        #expect(output.sent.last?.time == instant(2.5, after: start))
    }

    @Test
    func start_atALaterTime_staysAtThePositionUntilThen() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        var state = makeState(Fixtures.twoNotes, output: RecordingOutput())

        state.start(from: .seconds(1), at: start, musicTime: instant(2, after: start))

        #expect(state.position(at: start) == .seconds(1))
        #expect(state.position(at: instant(2, after: start)) == .seconds(1))
        #expect(state.position(at: instant(2.5, after: start)) == .milliseconds(1_500))
    }

    @Test
    func start_atATimeTooSoonForTheDumps_waitsForThem() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        let systemEvents = [MIDISequence.SystemEvent(time: .zero, message: Dumps.first)]
        var state = makeState(MIDISequence(events: [], systemEvents: systemEvents),
                              output: RecordingOutput())
        let soon = start.advanced(by: .microseconds(1))

        #expect(state.start(from: .seconds(1), at: start, musicTime: soon) == start.advanced(by: Dumps.time))
    }

    @Test
    func start_doesNotResendOtherSystemMessages() {
        let output = RecordingOutput()
        let systemEvents = [MIDISequence.SystemEvent(time: .zero, message: .start)]
        var state = MIDISequencePlayer.State(sequence: MIDISequence(events: [], systemEvents: systemEvents),
                                             router: MIDIRouter(outputs: [output]))

        state.start(from: .seconds(1), at: .now)

        #expect(output.sentSystem.isEmpty)
    }

    @Test
    func start_movesTheMusicLaterForResentDumps() {
        let output = RecordingOutput()
        var state = stateWithDumps(output: output)
        let start = ContinuousClock.now
        let music = musicStart(after: start, dumps: 1)

        state.start(from: .milliseconds(1_500), at: start)

        #expect(output.sent.first?.message == .programChange(1, 1))
        #expect(output.sent.first?.time == music)

        _ = state.sendDueEvents(now: music.advanced(by: .milliseconds(500)), scheduleAhead: .zero)

        #expect(output.sent.last?.message == .noteOn(1, 62, 100))
        #expect(output.sent.last?.time == music.advanced(by: .milliseconds(500)))
    }

    @Test
    func start_partwayThrough_resendsEarlierDumpsInOrder() {
        let output = RecordingOutput()
        var state = stateWithDumps(output: output)
        let start = ContinuousClock.now

        state.start(from: .seconds(10), at: start)

        #expect(output.sentSystem.map(\.message) == [Dumps.first, Dumps.second, Dumps.third])
        #expect(output.sentSystem.map(\.time) == [start,
                                                  start.advanced(by: Dumps.time),
                                                  start.advanced(by: Dumps.time + Dumps.time)])
    }

    @Test
    func start_partwayThrough_sendsProgramsThenPicksUp() {
        let output = RecordingOutput()
        var state = makeState(output: output)
        let start = ContinuousClock.now.advanced(by: .seconds(60))

        state.start(from: .milliseconds(1_500),
                    at: start)

        _ = state.sendDueEvents(now: start.advanced(by: .milliseconds(500)),
                                scheduleAhead: .milliseconds(20))

        #expect(output.sent.map(\.message) == [.programChange(1, 1), .noteOn(1, 62, 100)])
        #expect(output.sent.last?.time == start.advanced(by: .milliseconds(500)))
    }

    @Test
    func start_partwayThrough_skipsLaterDumpsOnceSent() {
        let output = RecordingOutput()
        var state = stateWithDumps(output: output)
        let start = ContinuousClock.now

        state.start(from: .milliseconds(1_500), at: start)

        #expect(output.sentSystem.map(\.message) == [Dumps.first])

        _ = state.sendDueEvents(now: start.advanced(by: .seconds(60)), scheduleAhead: .zero)

        #expect(output.sentSystem.map(\.message) == [Dumps.first, Dumps.second, Dumps.third, .start])
    }

    @Test
    func start_sendsVolumes_afterChannelSettings() {
        let output = RecordingOutput()
        var state = makeState(output: output)
        let start = ContinuousClock.now

        state.setVolumes([1: 64],
                         at: start)
        state.start(from: .seconds(1),
                    at: start)

        #expect(output.sent.map(\.message) == [.controlChange(1, .channelVolumeMSB, 64),
                                               .programChange(1, 1),
                                               .controlChange(1, .channelVolumeMSB, 64)])
    }

    @Test
    func start_withNoEarlierDumpsKeepsTheMusicOnTime() {
        let output = RecordingOutput()
        var state = stateWithDumps(output: output)
        let start = ContinuousClock.now

        state.start(from: .zero, at: start)

        #expect(output.sentSystem.isEmpty)
        #expect(state.anchorTime == start)
        #expect(state.anchorPosition == .zero)
    }

    @Test
    func stop_silencesEveryChannel() {
        let output = RecordingOutput()
        var state = makeState(output: output)

        state.start(from: .zero,
                    at: .now)
        state.stop(at: .now)

        let allNotesOff = output.sent.filter {
            if case .controlChange(_, .allNotesOff, _) = $0.message { true } else { false }
        }

        #expect(allNotesOff.count == 16)
    }

    @Test
    func stop_whileWaitingToStart_keepsThePosition() {
        let start = ContinuousClock.now.advanced(by: .seconds(60))
        var state = makeState(Fixtures.twoNotes, output: RecordingOutput())

        state.start(from: .seconds(1), at: start, musicTime: instant(2, after: start))
        state.stop(at: instant(1, after: start))

        #expect(state.position(at: instant(5, after: start)) == .seconds(1))
    }
}
