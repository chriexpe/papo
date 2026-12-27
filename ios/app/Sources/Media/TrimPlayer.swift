//! Plays what is kept of a sound while it is being cut, and takes the playhead along.

import AVFoundation
import PapoModel
import SwiftUI

@Observable
final class TrimPlayer {
    private(set) var isPlaying = false

    @ObservationIgnored private let trim: SoundTrim
    /// Kept for as long as the player reads it.
    @ObservationIgnored private let file: SoundFile
    @ObservationIgnored private let player: AVPlayer
    @ObservationIgnored private var clock: Any?
    @ObservationIgnored private var watch: NSKeyValueObservation?
    @ObservationIgnored private var news: (any NSObjectProtocol)?
    /// Until the player is where it is to begin.
    @ObservationIgnored private var beginning: Task<Void, Never>?

    init(_ file: SoundFile, trim: SoundTrim) {
        self.file = file
        self.trim = trim
        player = AVPlayer(playerItem: AVPlayerItem(asset: file.asset))
        // iOS tells most of this on threads of its own.
        watch = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.look() }
        }
        news = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.trim.rewind() }
        }
        clock = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.05, preferredTimescale: 1000), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.follow(time) }
        }
    }

    /// From the playhead, or from where the kept part begins, to where that ends.
    func play() {
        let played = trim.played
        player.currentItem?.forwardPlaybackEndTime = Self.time(played.upperBound)
        PlayingSound.begin(self)
        isPlaying = true
        beginning?.cancel()
        beginning = Task {
            _ = await player.seek(
                to: Self.time(played.lowerBound), toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled else { return }
            player.play()
            beginning = nil
        }
    }

    /// Its page goes away.
    func close() {
        pause()
        clock.map(player.removeTimeObserver)
        news.map(NotificationCenter.default.removeObserver)
        (clock, news, watch) = (nil, nil, nil)
    }

    /// iOS stops it too, at the end and for a phone call.
    private func look() {
        if beginning == nil, player.timeControlStatus == .paused { rest() }
    }

    private func rest() {
        isPlaying = false
        PlayingSound.end(self)
    }

    private func follow(_ time: CMTime) {
        if isPlaying, beginning == nil, time.isNumeric { trim.follow(playerSeconds: time.seconds) }
    }

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 1000)
    }
}

extension TrimPlayer: SoundSource {
    var soundMode: AVAudioSession.Mode { .default }

    func pause() {
        beginning?.cancel()
        beginning = nil
        player.pause()
        rest()
    }
}
