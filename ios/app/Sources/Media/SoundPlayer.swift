//! The sound that plays, of which there is one at a time in the whole app. It lives here and not in its
//! row, because it goes on when the row scrolls away, until its message or its conversation goes.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class SoundPlayer {
    enum State {
        /// Its file is on its way.
        case loading
        case playing
        case still
    }

    let files = SoundFiles()

    /// Which one it is. Nil while there is none.
    private(set) var id: AttachmentID?
    /// The message it is in, without which nobody could stop it.
    private(set) var messageId: String?
    private(set) var state = State.still
    /// Where each stands, in seconds, for as long as the app runs. Nothing for one at its start.
    private(set) var places: [AttachmentID: Double] = [:]

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var item: AVPlayerItem?
    /// Kept for as long as the player reads it.
    @ObservationIgnored private var file: SoundFile?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var news: [any NSObjectProtocol] = []
    @ObservationIgnored private var clock: Any?
    /// The last one, while it lasts: until then the player still tells the old place.
    @ObservationIgnored private var jump: UUID?

    /// Plays this one from where it stands, or again after its end. The one before stays where it is.
    func play(
        _ sound: FfiAttachment, in messageId: String?, of account: OpenAccount, problems: Outcomes
    ) {
        guard let id = AttachmentID(sound, of: account) else { return }
        if standsAtItsEnd(id) { jump(to: 0, in: id) }
        if id == self.id, let player {
            PlayingSound.begin(self)
            return player.play()
        }
        close()
        (self.id, self.messageId, state) = (id, messageId, .loading)
        // Already now, so that what the person plays while the file is on its way calls this one off.
        PlayingSound.begin(self)
        loading = Task {
            do {
                let file = try await files.file(of: sound, account: account)
                if !Task.isCancelled { start(file, id) }
            } catch {
                if Task.isCancelled { return }
                close()
                // Its row still has the button. A Retry up there could start it after its conversation
                // closed, where nothing stops it.
                problems.report(String(localized: "Couldn’t play this sound. Try again."))
            }
        }
    }

    /// Someone moved it there. No player goes on from its end.
    private func standsAtItsEnd(_ id: AttachmentID) -> Bool {
        guard case .plays(let lengthSeconds) = files.answers[id], let place = places[id] else {
            return false
        }
        return place > lengthSeconds - 0.1
    }

    /// Goes to a place, also in a sound that does not play.
    func jump(to seconds: Double, in id: AttachmentID) {
        places[id] = seconds
        guard id == self.id, let player else { return }
        let jump = UUID()
        self.jump = jump
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 1000), toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.jump == jump { self?.jump = nil }
            }
        }
    }

    /// Ends it and lets go of its file.
    func close() {
        loading?.cancel()
        player?.pause()
        clock.map { player?.removeTimeObserver($0) }
        news.forEach(NotificationCenter.default.removeObserver)
        (id, messageId, state) = (nil, nil, .still)
        (loading, clock) = (nil, nil)
        (player, item, file) = (nil, nil, nil)
        (watches, news, jump) = ([], [], nil)
        PlayingSound.end(self)
    }

    private func start(_ file: SoundFile, _ id: AttachmentID) {
        let item = AVPlayerItem(asset: file.asset)
        let player = AVPlayer(playerItem: item)
        (self.file, self.item, self.player) = (file, item, player)
        watch(player, item)
        if let place = places[id] { jump(to: place, in: id) }
        player.play()
    }

    /// iOS tells most of this on threads of its own.
    private func watch(_ player: AVPlayer, _ item: AVPlayerItem) {
        watches = [
            item.observe(\.status) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.look() }
            },
            player.observe(\.timeControlStatus) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.look() }
            },
        ]
        news = [
            NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.rewind(item) }
            },
            // iOS stops an app in the background, which would otherwise look as if it still played.
            NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.pause() }
            },
        ]
        clock = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 1000), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.tell(time) }
        }
    }

    private func look() {
        guard let id, let player, let item else { return }
        if item.status == .failed {
            // Its row becomes a file again, which another app may play.
            files.refuse(id)
            return close()
        }
        state = player.timeControlStatus == .paused ? .still : .playing
        if state == .still { PlayingSound.end(self) } else { PlayingSound.begin(self) }
    }

    private func tell(_ time: CMTime) {
        guard let id, jump == nil, time.isNumeric else { return }
        places[id] = time.seconds
    }

    /// Back to the start after its end. The news of one can still be on its way when another plays.
    private func rewind(_ ended: AVPlayerItem) {
        guard let id, ended === item else { return }
        jump(to: 0, in: id)
    }
}

extension SoundPlayer: SoundSource {
    var soundMode: AVAudioSession.Mode { .default }

    func pause() {
        if player == nil { close() } else { player?.pause() }
    }
}
