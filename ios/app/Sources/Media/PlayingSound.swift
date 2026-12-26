//! The iPhone's sound, of which the app has one: whose it is while the app plays something that a
//! person started, what changes while a call or a recording has it, and when other apps get it back.

import AVFoundation

/// A video or a sound that can be heard.
@MainActor protocol SoundSource: AnyObject {
    var soundMode: AVAudioSession.Mode { get }

    /// Another one plays.
    func pause()
}

enum PlayingSound {
    /// Whose it is or was last. Kept when other apps have it again: a video that only scrolled away
    /// still has to hear that another one plays, or it goes on by itself when it comes back.
    private static weak var source: (any SoundSource)?
    /// Hands the sound on, once nothing of the app needs it.
    private static var silence: Task<Void, Never>?
    /// Other apps have it, and iOS may have used it in its own way since, as its camera does.
    private static var isGivenBack = true
    /// The source plays at this moment. It may also stand still beside a call that goes on.
    private static var plays = false
    /// Who has it as a call does, with the microphone. What the app plays meanwhile is heard beside
    /// that and by its rules.
    private static var talkers: Set<Talker> = []
    private static var isInCall: Bool { !talkers.isEmpty }
    /// Ends once the call's rules are in force, or with false when iOS refused them.
    private static var callRules: Task<Bool, Never>?
    /// A voice message is being recorded, or its microphone is not closed yet. The rules change under it
    /// for nobody: it could lose the microphone, and all that it heard.
    private static weak var recording: RecordingSession?

    enum Talker {
        case call
        /// The tests in the settings.
        case test
    }

    /// `next` plays or is about to. Whatever of the app played before stands still, and what other apps
    /// play falls silent when it begins. It can be heard with the silent switch on too, because
    /// somebody asked for it.
    static func begin(_ next: any SoundSource) {
        silence?.cancel()
        plays = true
        let last = source
        guard last !== next || isGivenBack else { return }
        // Before the last one stops, whose end would otherwise be taken for the end of all sound.
        (source, isGivenBack) = (next, false)
        if last !== next { last?.pause() }
        if !isInCall, recording == nil { SoundRules.play(next.soundMode) }
    }

    /// `last` stands still or is gone. Others do not get the sound at once: a finger that moves along a
    /// video also stops it.
    static func end(_ last: any SoundSource) {
        guard source === last else { return }
        plays = false
        silence?.cancel()
        silence = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            isGivenBack = true
            if !isInCall, recording == nil { await SoundRules.giveBack() }
        }
    }

    /// `next` is about to open the microphone. What the app plays stands still, and so does what other
    /// apps play. False when iOS does not give the sound, or a call has it. `endRecording` follows in
    /// any case.
    static func beginRecording(_ next: RecordingSession) async -> Bool {
        guard !isInCall else { return false }
        recording = next
        let last = source
        (source, isGivenBack, plays) = (next, false, false)
        // The last recording leaves itself here. To pause it would end the one that begins.
        if last !== next { last?.pause() }
        silence?.cancel()
        // It may be handing the sound on right now, which would take it from the microphone.
        await silence?.value
        return await SoundRules.startRecording()
    }

    /// The microphone is closed. Whatever ended the recording by playing goes on by its own rules.
    static func endRecording(_ last: RecordingSession) {
        guard recording === last else { return }
        recording = nil
        if !isInCall { handOn() }
    }

    /// A call is about to open the microphone and the speaker, or a test of them. What the app plays
    /// stands still, and so does what other apps play. A recording ends first. False when iOS does not
    /// give the sound, as during a phone call.
    @discardableResult
    static func beginCall(for talker: Talker = .call) async -> Bool {
        let isFirst = !isInCall
        if talkers.insert(talker).inserted { source?.pause() }
        if isFirst {
            // It may be handing the sound on right now, which would take it from the call.
            let last = silence
            last?.cancel()
            callRules = Task { [recording] in
                await recording?.makeWayForCall()
                await last?.value
                return await SoundRules.startCall()
            }
        }
        return await callRules?.value ?? false
    }

    /// The call is over, or the test. When it was the last one, what the app played beside it goes on by
    /// its own rules.
    static func endCall(for talker: Talker = .call) {
        guard talkers.remove(talker) != nil, !isInCall else { return }
        handOn()
    }

    /// A call took the sound again after iOS had it, and was left at the same moment.
    static func callIsGone() {
        if !isInCall, recording == nil { handOn() }
    }

    /// To what the app plays, or to other apps. Those wait a moment: the engine may still close its
    /// microphone, the next test may follow, or the person plays something, which would stop again if
    /// the sound went just then.
    private static func handOn() {
        silence?.cancel()
        let mode = plays ? source?.soundMode : nil
        if mode == nil { isGivenBack = true }
        silence = Task { [callRules] in
            _ = await callRules?.value
            if mode == nil { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            if let mode { SoundRules.play(mode) } else { await SoundRules.giveBack() }
        }
    }
}

/// How iOS treats the app's sound. All of it may take a while. When iOS refuses, there is nothing to
/// do about it: what plays is then heard by the rules before.
enum SoundRules {
    nonisolated static func play(_ mode: AVAudioSession.Mode) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: mode)
    }

    @concurrent
    nonisolated static func giveBack() async {
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Speaks from the loudspeaker unless headphones or something of the kind are connected.
    ///
    /// Without company the first time, so that music stops. In company from then on: a video that the
    /// person opens in another app is heard beside the call, where it would otherwise end its sound.
    /// False while iOS has the sound for something else, such as a phone call.
    @concurrent
    nonisolated static func startCall() async -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .videoChat)
            try session.setActive(true)
        } catch {
            return false
        }
        try? session.setCategory(.playAndRecord, mode: .videoChat, options: .mixWithOthers)
        return true
    }

    /// After iOS took the sound for something else, such as a phone call, or lost all of its own.
    /// False while it does not give it back.
    @concurrent
    nonisolated static func resumeCall() async -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .videoChat, options: .mixWithOthers)
            try session.setActive(true)
            return true
        } catch {
            return false
        }
    }
}
