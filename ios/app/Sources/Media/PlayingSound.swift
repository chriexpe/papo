//! The iPhone's sound while the app plays something that a person started. When that is, is the
//! player's to say.

import AVFoundation

enum PlayingSound {
    /// From now on it can be heard with the silent switch on too, because somebody asked for it. What
    /// other apps play falls silent when it begins.
    static func prepare() {
        // Without it the video still plays, only by the rules of a game or a click.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    /// Lets the others go on. Call it when nothing plays. iOS takes a while over it.
    @concurrent
    nonisolated static func giveBack() async {
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }
}
