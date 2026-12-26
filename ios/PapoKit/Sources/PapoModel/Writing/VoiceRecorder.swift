//! The one voice message of the app that is being recorded, in whichever conversation: how it begins,
//! what ends it, and that it lands among the files of the message there. Nothing is sent by it. The
//! recording itself is the SDK's, the microphone's permission and the iPhone's sound are
//! `RecordingDevice`'s.

import Foundation
public import Observation
public import PapoFFI

@MainActor
@Observable
public final class VoiceRecorder {
    /// What shows while it records.
    public struct Progress: Equatable, Sendable {
        public fileprivate(set) var milliseconds: UInt64 = 0
        /// How loud it was in dBov, the oldest first.
        public fileprivate(set) var levels: [Int8] = []
        /// It was stopped, and its end is still being written.
        public fileprivate(set) var isFinishing = false
    }

    /// What became of a press on the microphone, as far as its conversation does not show it.
    public enum Ending: Equatable, Sendable {
        /// Nothing more is to be said: it is in the message, or the field says why not.
        case settled
        /// It is in the message, and the person had left the conversation or the app.
        case keptAway
        /// It is not, and the person had left.
        case lostAway(RecordingProblem)
        /// The person does not let the app use the microphone.
        case refused
    }

    /// Of the one that is under way.
    public private(set) var progress = Progress()
    private var take: Take?

    @ObservationIgnored private let device: any RecordingDevice
    @ObservationIgnored private let isInCall: () -> Bool
    @ObservationIgnored private let begin: Begin

    typealias Begin = (FfiSession, String, FfiRecordingRequest) throws -> FfiRecording

    /// A press that lasts this long records only until the finger lets go.
    static let shortestHold = Duration.milliseconds(350)

    /// `isInCall` says whether the app is in a call or on its way into one.
    public convenience init(device: any RecordingDevice, isInCall: @escaping () -> Bool) {
        self.init(device: device, isInCall: isInCall) { session, channelId, request in
            try session.recordVoice(channelId: channelId, request: request)
        }
    }

    init(device: any RecordingDevice, isInCall: @escaping () -> Bool, begin: @escaping Begin) {
        self.device = device
        self.isInCall = isInCall
        self.begin = begin
    }

    /// Whether the field of this conversation shows a recording in its place.
    public func isRecording(in composer: Composer) -> Bool {
        take.map { $0.composer === composer && !$0.isDiscarded } ?? false
    }

    // MARK: Beginning

    /// The microphone was pressed. The first time ever that only brings iOS's question about it.
    ///
    /// The value comes once the recording is over, or did not begin.
    public func start(
        in composer: Composer, with settings: FfiRecorderSettings
    ) -> Task<Ending, Never> {
        composer.recordingProblem = nil
        if take != nil { return refuse(.stillFinishing, in: composer) }
        if isInCall() { return refuse(.inCall, in: composer) }
        guard composer.beginAttaching() else { return Task { .settled } }
        switch device.microphoneAccess {
        case .refused: return Task { .refused }
        case .unasked: return Task { await device.askForMicrophone() ? .settled : .refused }
        case .allowed: break
        }
        progress = Progress()
        take = Take(composer: composer)
        return Task {
            let result = await record(for: composer, with: settings)
            // Before anybody hears of it, and only now: until then the microphone may be open.
            device.giveSoundBack()
            return end(with: result)
        }
    }

    private func refuse(_ problem: RecordingProblem, in composer: Composer) -> Task<Ending, Never> {
        composer.recordingProblem = problem
        return Task { .settled }
    }

    // MARK: Ending

    /// The finger that pressed the microphone let go.
    public func letGo(after held: Duration) {
        if held >= Self.shortestHold { stop() }
    }

    /// Ends it and keeps what there is.
    public func stop() {
        guard take != nil, !progress.isFinishing else { return }
        progress.isFinishing = true
        try? take?.recording?.stop()
    }

    /// Ends it and keeps nothing.
    public func discard() {
        guard take != nil else { return }
        take?.isDiscarded = true
        try? take?.recording?.cancel()
    }

    /// The person left the conversation of `composer`, or any when they left the app. It ends, and what
    /// there is of it is kept there.
    public func leave(_ composer: Composer? = nil) {
        guard let take, composer == nil || take.composer === composer else { return }
        self.take?.hasLeft = true
        stop()
    }

    /// A call is about to begin, which needs the microphone. Returns as `ended`.
    public func makeWayForCall() async {
        guard take != nil else { return }
        take?.madeWay = true
        stop()
        await ended()
    }

    /// Returns once the microphone is closed and what was recorded is in its message. A microphone that
    /// does not come out of its opening or its end is waited for only for some seconds, which is more
    /// than the SDK gives one that was stopped.
    public func ended() async {
        let giveUp = ContinuousClock.now + .seconds(6)
        while take != nil, ContinuousClock.now < giveUp {
            guard (try? await Task.sleep(for: .milliseconds(20))) != nil else { return }
        }
    }

    // MARK: One recording

    private struct Take {
        let composer: Composer
        /// Nil until the sound is the app's.
        var recording: FfiRecording?
        var isDiscarded = false
        var hasLeft = false
        var madeWay = false
    }

    private enum Result {
        case recorded(FfiStagedAttachment, name: String, FfiRecordingEnd)
        case failed(RecordingProblem)
        /// The person did not want it, or its account signed out.
        case nothing
    }

    private func record(
        for composer: Composer, with settings: FfiRecorderSettings
    ) async -> Result {
        guard await device.takeSound() else {
            return .failed(isInCall() ? .inCall : .microphoneBusy)
        }
        if take?.isDiscarded == true { return .nothing }
        // It ended on the way here.
        if progress.isFinishing { return .failed(.nothingRecorded) }
        let recording: FfiRecording
        do {
            recording = try begin(
                composer.session, composer.channelId,
                FfiRecordingRequest(
                    startedLocal: FfiLocalDateTime(.now), maxBytes: attachmentLimitBytes(),
                    settings: settings))
        } catch {
            return RecordingProblem(refusal: error).map(Result.failed) ?? .nothing
        }
        // Not before it is over: that would discard it.
        defer { recording.release() }
        take?.recording = recording
        return await follow(recording)
    }

    private func follow(_ recording: FfiRecording) async -> Result {
        guard let states = try? recording.subscribe() else { return .nothing }
        defer { states.cancel() }
        while let state = try? await states.next() {
            switch state {
            case .starting: break
            case .recording(let elapsedMs, let levels):
                (progress.milliseconds, progress.levels) = (elapsedMs, levels)
            case .finishing(let elapsedMs):
                (progress.milliseconds, progress.isFinishing) = (elapsedMs, true)
            case .completed(let staged, let name, _, let end):
                return .recorded(staged, name: name, end)
            case .discarded(.empty): return .failed(.nothingRecorded)
            case .discarded: return .nothing
            case .failed(let failure): return .failed(RecordingProblem(failure))
            }
        }
        // The SDK closed.
        return .nothing
    }

    private func end(with result: Result) -> Ending {
        guard let take else { return .settled }
        self.take = nil
        if take.isDiscarded { return .settled }
        switch result {
        case .nothing: return .settled
        case .failed(.nothingRecorded) where take.hasLeft: return .settled
        case .failed(let problem):
            let problem = take.madeWay && problem == .nothingRecorded ? .callTookOver : problem
            if take.hasLeft { return .lostAway(problem) }
            take.composer.recordingProblem = problem
            return .settled
        case .recorded(let file, let name, let end):
            guard take.composer.attach(file, recordedAs: name) else { return .settled }
            if take.hasLeft { return .keptAway }
            take.composer.recordingProblem =
                take.madeWay ? .callTookOver : RecordingProblem(earlyEnd: end)
            return .settled
        }
    }
}

extension RecordingProblem {
    /// Nil for one that the person ended.
    fileprivate init?(earlyEnd: FfiRecordingEnd) {
        switch earlyEnd {
        case .limitReached: self = .reachedLimit(bytes: attachmentLimitBytes())
        case .microphoneTaken: self = .callTookOver
        case .stopped, .unrecognized: return nil
        }
    }
}

extension FfiRecorderSettings {
    /// The microphone as calls use it.
    public init(_ call: FfiCallSettings) {
        self.init(
            inputVolumePercent: call.inputVolumePercent, noiseSuppression: call.noiseSuppression,
            noiseSuppressionLevel: call.noiseSuppressionLevel)
    }
}

extension FfiLocalDateTime {
    /// By the clock on the wall there, in the calendar that the SDK reads.
    init(_ date: Date, in timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date)
        self.init(
            year: Int32(parts.year ?? 0), month: UInt32(parts.month ?? 0),
            day: UInt32(parts.day ?? 0), hour: UInt32(parts.hour ?? 0),
            minute: UInt32(parts.minute ?? 0), second: UInt32(parts.second ?? 0))
    }
}
