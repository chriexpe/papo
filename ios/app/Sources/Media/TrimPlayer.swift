//! Plays what is kept of a sound or a film while it is being cut, and takes the playhead along. A film
//! that stands still shows the place that a finger is at.

import AVFoundation
import PapoModel
import SwiftUI

@Observable
final class TrimPlayer {
    private(set) var isPlaying = false

    @ObservationIgnored let player: AVPlayer
    @ObservationIgnored private let trim: MediaTrim
    @ObservationIgnored private var clock: Any?
    @ObservationIgnored private var watch: NSKeyValueObservation?
    @ObservationIgnored private var news: (any NSObjectProtocol)?
    /// Until the player is where it is to begin.
    @ObservationIgnored private var beginning: Task<Void, Never>?
    /// Where a film that stands still goes next, and what takes it there.
    @ObservationIgnored private var shown: CMTime?
    @ObservationIgnored private var showing: Task<Void, Never>?

    /// The asset has to stay readable until `close`.
    init(_ asset: AVAsset, trim: MediaTrim) {
        self.trim = trim
        let item = AVPlayerItem(asset: asset)
        player = AVPlayer(playerItem: item)
        // iOS tells most of this on threads of its own.
        watch = player.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.look() }
        }
        news = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil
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
        shown = nil
        beginning?.cancel()
        beginning = Task {
            _ = await player.seek(
                to: Self.time(played.lowerBound), toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled else { return }
            player.play()
            beginning = nil
        }
    }

    /// Takes a film that stands still to this time. Each picture is drawn before the next is asked for,
    /// or none would come while a finger moves.
    func show(_ time: UInt64) {
        guard !isPlaying else { return }
        shown = Self.time(trim.playerSeconds(time))
        guard showing == nil else { return }
        showing = Task {
            while let next = shown, !isPlaying {
                shown = nil
                _ = await player.seek(to: next, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            showing = nil
        }
    }

    /// Its page goes away.
    func close() {
        pause()
        shown = nil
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
        CMTime(seconds: seconds, preferredTimescale: 1_000_000)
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

/// The picture of a player without any buttons.
struct PlayerPicture: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> Screen {
        let screen = Screen()
        screen.shown.player = player
        screen.shown.videoGravity = .resizeAspect
        return screen
    }

    func updateUIView(_ screen: Screen, context: Context) {}

    final class Screen: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }

        var shown: AVPlayerLayer {
            guard let layer = layer as? AVPlayerLayer else { preconditionFailure("made above") }
            return layer
        }
    }
}
