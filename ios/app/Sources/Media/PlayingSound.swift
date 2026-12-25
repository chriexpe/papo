//! The iPhone's sound while the app plays something that a person started: whose it is, and when other
//! apps get it back.

import AVFoundation

/// A video or a sound that can be heard.
@MainActor protocol SoundSource: AnyObject {
    var soundMode: AVAudioSession.Mode { get }

    /// Another one plays.
    func pause()
}

enum PlayingSound {
    /// Whose it is, until other apps have it again.
    private static weak var source: (any SoundSource)?
    private static var silence: Task<Void, Never>?

    /// `next` plays or is about to. Whatever of the app played before stands still, and what other apps
    /// play falls silent when it begins. It can be heard with the silent switch on too, because
    /// somebody asked for it.
    static func begin(_ next: any SoundSource) {
        silence?.cancel()
        guard source !== next else { return }
        source?.pause()
        source = next
        // Without it `next` still plays, only by the rules of a game or a click.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: next.soundMode)
    }

    /// `last` stands still or is gone. Others do not get the sound at once: a finger that moves along a
    /// video also stops it.
    static func end(_ last: any SoundSource) {
        guard source === last else { return }
        silence?.cancel()
        silence = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            source = nil
            await giveBack()
        }
    }

    /// iOS takes a while over it.
    @concurrent
    private nonisolated static func giveBack() async {
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }
}
