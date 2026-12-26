//! Voice messages, from the press on the microphone to the message that the server gets. The proof's
//! client has no recorder, so what the SDK says of a recording is made up here.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// An iPhone that notes what recording asks of it.
@MainActor
private final class NotingDevice: RecordingDevice {
    var microphoneAccess = MicrophoneAccess.allowed
    var answer = true
    var letsSoundBeTaken = true
    var whileTakingSound: () -> Void = {}
    private(set) var hasSound = false
    private(set) var asked = 0

    func askForMicrophone() async -> Bool {
        asked += 1
        microphoneAccess = answer ? .allowed : .refused
        return answer
    }

    func takeSound() async -> Bool {
        hasSound = letsSoundBeTaken
        whileTakingSound()
        return letsSoundBeTaken
    }

    func giveSoundBack() { hasSound = false }
}

/// Says what a test has it say, and notes what it is asked for. All of it on the main actor.
private final class ScriptedRecording: FfiRecording, @unchecked Sendable {
    let script = AsyncStream<FfiRecordingState>.makeStream()
    private(set) var isStopped = false
    private(set) var isCancelled = false
    private(set) var isReleased = false

    init() { super.init(noHandle: NoHandle()) }

    required init(unsafeFromHandle handle: UInt64) { fatalError("has none") }

    func say(_ state: FfiRecordingState) { script.continuation.yield(state) }

    override func stop() { isStopped = true }
    override func cancel() { isCancelled = true }
    override func release() { isReleased = true }
    override func subscribe() -> FfiRecordingSubscription { Script(script.stream) }

    private final class Script: FfiRecordingSubscription, @unchecked Sendable {
        private let states: AsyncStream<FfiRecordingState>

        init(_ states: AsyncStream<FfiRecordingState>) {
            self.states = states
            super.init(noHandle: NoHandle())
        }

        required init(unsafeFromHandle handle: UInt64) { fatalError("has none") }

        override func next() async -> FfiRecordingState? { await states.first { _ in true } }
        override func cancel() {}
    }
}

/// A field, the recorder, and what it runs on.
@MainActor
private final class Studio {
    let device = NotingDevice()
    let recording = ScriptedRecording()
    let session: FfiSession
    let composer: Composer
    var isInCall = false
    private(set) var requests: [FfiRecordingRequest] = []
    private(set) lazy var recorder = VoiceRecorder(
        device: device, isInCall: { [unowned self] in isInCall },
        begin: { [unowned self] _, channelId, request in
            #expect(channelId == composer.channelId)
            #expect(device.hasSound)
            requests.append(request)
            return recording
        })

    init(_ session: FfiSession, _ composer: Composer) {
        (self.session, self.composer) = (session, composer)
    }

    var isRecording: Bool { recorder.isRecording(in: composer) }

    func press() -> Task<VoiceRecorder.Ending, Never> {
        recorder.start(in: composer, with: FfiRecorderSettings(defaultCallSettings()))
    }

    /// Presses the microphone, and lets it record for a second.
    func record() async throws -> Task<VoiceRecorder.Ending, Never> {
        let ending = press()
        recording.say(.recording(elapsedMs: 1000, levels: [-127, -20]))
        try await eventually { self.recorder.progress.milliseconds == 1000 }
        return ending
    }

    /// The SDK has written it.
    func complete(_ end: FfiRecordingEnd = .stopped) async throws {
        let file = try await session.beginAttachmentInput().copy(Data("a voice".utf8))
        recording.say(
            .completed(
                staged: file, name: "audio_20261203_141502.ogg", durationMs: 1000, ended: end))
    }
}

@MainActor
private func withStudio(
    settings: DeviceSettings = DeviceSettings(), _ body: @MainActor (Studio) async throws -> Void
) async throws {
    try await withComposer(settings: settings) { _, session, composer in
        try await body(Studio(session, composer))
    }
}

@MainActor
@Suite struct VoiceRecorderTests {
    private let name = "audio_20261203_141502.ogg"

    // MARK: Beginning

    @Test(.timeLimit(.minutes(1)))
    func theFirstPressOnlyAsksForTheMicrophone() async throws {
        try await withStudio { studio in
            studio.device.microphoneAccess = .unasked
            let first = studio.press()
            #expect(!studio.isRecording)
            #expect(await first.value == .settled)
            #expect(studio.requests.isEmpty && !studio.device.hasSound)

            let second = try await studio.record()
            #expect(studio.isRecording && studio.device.asked == 1)
            studio.recorder.discard()
            studio.recording.say(.discarded(reason: .cancelled))
            _ = await second.value
        }
    }

    @Test(.timeLimit(.minutes(1)), arguments: [MicrophoneAccess.unasked, .refused])
    func withoutTheMicrophoneNothingBegins(_ access: MicrophoneAccess) async throws {
        try await withStudio { studio in
            (studio.device.microphoneAccess, studio.device.answer) = (access, false)
            #expect(await studio.press().value == .refused)
            #expect(!studio.isRecording && studio.requests.isEmpty)
            #expect(studio.composer.recordingProblem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nobodyRecordsDuringACall() async throws {
        try await withStudio { studio in
            studio.isInCall = true
            #expect(await studio.press().value == .settled)
            #expect(studio.composer.recordingProblem == .inCall)
            #expect(studio.requests.isEmpty && !studio.device.hasSound)

            // Writing goes on, and that is no news any more.
            studio.composer.editText { $0.edit(to: "then I write") }
            #expect(studio.composer.recordingProblem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPhoneCallKeepsTheMicrophone() async throws {
        try await withStudio { studio in
            studio.device.letsSoundBeTaken = false
            #expect(await studio.press().value == .settled)
            #expect(studio.composer.recordingProblem == .microphoneBusy)
            #expect(studio.requests.isEmpty && !studio.isRecording)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aClientWithoutARecorderSaysSo() async throws {
        try await withComposer { _, _, composer in
            let device = NotingDevice()
            let recorder = VoiceRecorder(device: device, isInCall: { false })
            let settings = FfiRecorderSettings(defaultCallSettings())
            #expect(await recorder.start(in: composer, with: settings).value == .settled)
            #expect(composer.recordingProblem == .unsupported)
            #expect(!device.hasSound && !recorder.isRecording(in: composer))
        }
    }

    // MARK: Keeping it

    @Test(.timeLimit(.minutes(1)))
    func whatWasRecordedGoesWithTheMessage() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            #expect(studio.requests.first?.maxBytes == attachmentLimitBytes())
            #expect(studio.recorder.progress.levels == [-127, -20])
            studio.recorder.stop()
            #expect(studio.recorder.progress.isFinishing && studio.recording.isStopped)
            // The microphone can be open until the SDK says that it is over.
            #expect(studio.device.hasSound && !studio.recording.isReleased)

            try await studio.complete()
            #expect(await ending.value == .settled)
            #expect(!studio.isRecording && !studio.device.hasSound)
            #expect(studio.recording.isReleased && !studio.recording.isCancelled)
            #expect(studio.composer.fileNames == [name] && studio.composer.canSend)
            #expect(studio.composer.draft.attachments.first?.sizeBytes == 7)
            #expect(studio.composer.recordingProblem == nil)

            await studio.composer.saveNow()
            #expect(try await studio.session.storedFileNames(studio.composer) == [name])
            let sent = try await studio.composer.sentFiles(in: studio.session)
            #expect(sent.map(\.originalFileName) == [name])
        }
    }

    /// The name is what other apps know a voice message by.
    @Test(.timeLimit(.minutes(1)))
    func aVoiceMessageKeepsItsNameAmongAnonymizedFiles() async throws {
        let suite = "VoiceRecorderTests." + UUID().uuidString
        let store = try #require(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let settings = DeviceSettings(store: store)
        settings.anonymizesAttachments = true
        try await withStudio(settings: settings) { studio in
            let ending = try await studio.record()
            studio.recorder.stop()
            try await studio.complete()
            _ = await ending.value
            #expect(studio.composer.draft.attachments.first?.isUndecided == false)
            #expect(studio.composer.fileNames == [name])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aShortPressGoesOnAndAHoldEndsWithTheFinger() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            studio.recorder.letGo(after: .milliseconds(349))
            #expect(!studio.recording.isStopped)
            studio.recorder.letGo(after: .milliseconds(350))
            #expect(studio.recording.isStopped)
            try await studio.complete()
            _ = await ending.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoeverLeavesIsToldThatItWasKept() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            let other = try studio.session.composer(ofOtherChannel: studio.composer)
            studio.recorder.leave(other)
            #expect(!studio.recording.isStopped)
            studio.recorder.leave(studio.composer)
            #expect(studio.recording.isStopped)
            try await studio.complete()
            #expect(await ending.value == .keptAway)
            #expect(studio.composer.fileNames == [name])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theAppIsLeftOnlyOnceItIsInTheMessage() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            studio.recorder.leave()
            async let ended: Void = studio.recorder.ended()
            try await studio.complete()
            await ended
            #expect(studio.composer.fileNames == [name])
            #expect(await ending.value == .keptAway)
        }
    }

    @Test(
        .timeLimit(.minutes(1)),
        arguments: [
            (FfiRecordingEnd.limitReached, RecordingProblem.reachedLimit(bytes: 104_857_600)),
            (.microphoneTaken, .callTookOver),
        ])
    func whatEndsEarlyIsKeptAndSaysWhy(end: FfiRecordingEnd, problem: RecordingProblem)
        async throws
    {
        try await withStudio { studio in
            let ending = try await studio.record()
            try await studio.complete(end)
            #expect(await ending.value == .settled)
            #expect(studio.composer.fileNames == [name])
            #expect(studio.composer.recordingProblem == problem)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCallWaitsUntilTheMicrophoneIsClosed() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            var isFree = false
            let call = Task {
                await studio.recorder.makeWayForCall()
                isFree = true
            }
            try await eventually { studio.recording.isStopped }
            #expect(!isFree && studio.device.hasSound)
            try await studio.complete()
            await call.value
            #expect(!studio.device.hasSound)
            _ = await ending.value
            #expect(studio.composer.fileNames == [name])
            #expect(studio.composer.recordingProblem == .callTookOver)
        }
    }

    // MARK: Not keeping it

    @Test(.timeLimit(.minutes(1)))
    func whatIsDiscardedIsGoneAtOnce() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            studio.recorder.discard()
            #expect(!studio.isRecording && studio.recording.isCancelled)
            // The SDK had written it before it heard of that.
            try await studio.complete()
            #expect(await ending.value == .settled)
            #expect(studio.composer.fileNames.isEmpty && !studio.device.hasSound)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFingerThatIsFasterThanTheSoundRecordsNothing() async throws {
        try await withStudio { studio in
            studio.device.whileTakingSound = { studio.recorder.stop() }
            #expect(await studio.press().value == .settled)
            #expect(studio.requests.isEmpty && !studio.device.hasSound)
            #expect(studio.composer.recordingProblem == .nothingRecorded)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aLostRecordingIsToldWhereThePersonIs() async throws {
        for hasLeft in [false, true] {
            try await withStudio { studio in
                let ending = try await studio.record()
                if hasLeft { studio.recorder.leave() }
                studio.recording.say(.failed(reason: .deviceFailed))
                #expect(
                    await ending.value == (hasLeft ? .lostAway(.microphoneStopped) : .settled))
                #expect(
                    studio.composer.recordingProblem == (hasLeft ? nil : .microphoneStopped))
                #expect(studio.composer.fileNames.isEmpty && !studio.device.hasSound)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAccountThatSignsOutEndsItWithoutAWord() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            studio.recording.say(.discarded(reason: .closed))
            #expect(await ending.value == .settled)
            #expect(studio.composer.recordingProblem == nil && !studio.isRecording)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNextOneWaitsForTheEndOfTheLast() async throws {
        try await withStudio { studio in
            let ending = try await studio.record()
            studio.recorder.leave(studio.composer)
            let other = try studio.session.composer(ofOtherChannel: studio.composer)
            let settings = FfiRecorderSettings(defaultCallSettings())
            #expect(await studio.recorder.start(in: other, with: settings).value == .settled)
            #expect(other.recordingProblem == .stillFinishing)
            #expect(!studio.recorder.isRecording(in: other))
            try await studio.complete()
            #expect(await ending.value == .keptAway)
        }
    }

    // MARK: Its name

    @Test func itIsNamedAfterTheClockOnTheWall() throws {
        let noon = Date(timeIntervalSince1970: 1_796_299_502)
        let saoPaulo = try #require(TimeZone(secondsFromGMT: -3 * 3600))
        let time = FfiLocalDateTime(noon, in: saoPaulo)
        #expect((time.year, time.month, time.day) == (2026, 12, 3))
        #expect((time.hour, time.minute, time.second) == (9, 5, 2))
    }
}

extension FfiSession {
    /// The field of another conversation.
    @MainActor
    fileprivate func composer(ofOtherChannel composer: Composer) throws -> Composer {
        try Composer(
            session: self, channelId: UUID().uuidString.lowercased(), saveDelay: .seconds(600))
    }
}
