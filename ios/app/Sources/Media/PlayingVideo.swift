//! The video that plays, of which there is one at a time in the whole app, with Apple's player around
//! it. It lives here and not in its row, because rows come and go: it stops while no row shows it and
//! goes on when one does again.

import AVFoundation
import AVKit
import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class PlayingVideo: NSObject {
    struct ID: Hashable {
        let account: FfiAccountId
        let attachment: String
    }

    enum Failure {
        /// It can be tried again.
        case passing
        /// The iPhone never plays it.
        case lasting
    }

    /// Which one it is. Nil while there is none.
    private(set) var id: ID?
    /// Why it stopped for good. It waits to be played again or closed then.
    private(set) var failure: Failure?
    /// False while it stands still, by whomever.
    private(set) var isPlaying = false

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var item: AVPlayerItem?
    @ObservationIgnored private var stream: StreamedAsset?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var breakWatch: (any NSObjectProtocol)?
    /// Apple's player with its buttons, which also fills the screen.
    @ObservationIgnored private var page: AVPlayerViewController?
    @ObservationIgnored private var isFullScreen = false
    /// Whether it goes on by itself once a row shows it again.
    @ObservationIgnored private var goesOn = false
    @ObservationIgnored private var leaving: Task<Void, Never>?
    @ObservationIgnored private var silence: Task<Void, Never>?
    /// Where those that were left before their end go on, for as long as the app runs.
    @ObservationIgnored private var places: [ID: CMTime] = [:]

    /// Whether it is this one, playing or not.
    func isAbout(_ video: FfiAttachment, of account: OpenAccount) -> Bool {
        id != nil && id == ID(video, of: account)
    }

    /// Plays this one, where it was left, and ends the one before. Also tries a failed one again.
    func play(_ video: FfiAttachment, of account: OpenAccount) {
        guard let id = ID(video, of: account) else { return }
        close()
        let stream = StreamedAsset(
            id.attachment, type: video.videoType, of: account.session)
        let item = AVPlayerItem(asset: stream.asset)
        let player = AVPlayer(playerItem: item)
        (self.id, self.stream, self.item, self.player) = (id, stream, item, player)
        watch(player, item)
        if let place = places[id] { player.seek(to: place) }
        PlayingSound.prepare()
        player.play()
    }

    func pause() { player?.pause() }

    /// Ends it and lets go of its download, for which every other player of the file waits. Not while
    /// it fills the screen: the row under it may go then.
    func close() {
        guard id != nil, !isFullScreen else { return }
        if failure == nil { keepPlace() }
        player?.pause()
        page?.player = nil
        page?.leaveParent()
        stream?.close()
        leaving?.cancel()
        breakWatch.map(NotificationCenter.default.removeObserver)
        (id, failure, isPlaying, goesOn) = (nil, nil, false, false)
        (player, item, stream, page) = (nil, nil, nil, nil)
        (watches, breakWatch) = ([], nil)
        fallSilent()
    }

    /// Remembers where to go on, which is nowhere at the start and at the end.
    private func keepPlace() {
        guard let id, let player, let item else { return }
        let place = player.currentTime()
        let hasBegun = place.isNumeric && place > .zero
        // One that ended before it could begin still goes on where it was left before.
        guard hasBegun || item.status == .readyToPlay else { return }
        places[id] = hasBegun && place < item.duration ? place : nil
    }

    // MARK: - What the player does

    /// iOS tells all of this on threads of its own.
    private func watch(_ player: AVPlayer, _ item: AVPlayerItem) {
        watches = [
            item.observe(\.status) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.look() }
            },
            player.observe(\.timeControlStatus) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.look() }
            },
        ]
        // It broke off in the middle.
        breakWatch = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.fail(item) }
        }
    }

    private func look() {
        guard let player, let item else { return }
        if item.status == .failed { fail(item) }
        isPlaying = player.timeControlStatus == .playing
        if isStanding { fallSilent() } else { silence?.cancel() }
    }

    /// Whether the person or the player stopped it. Not while it waits for its download.
    private var isStanding: Bool { player?.timeControlStatus == .paused }

    /// The news of one can still be on its way when another plays.
    private func fail(_ broken: AVPlayerItem) {
        guard broken === item, failure == nil, let stream else { return }
        keepPlace()
        Task {
            let mayWorkLater = await stream.reader.mayWorkLater
            guard stream === self.stream else { return }
            failure = mayWorkLater ? .passing : .lasting
            // Other apps get the sound back, also while it still fills the screen.
            player?.pause()
            // Nobody reads it any more.
            stream.close()
        }
    }

    /// Not at once: a finger that moves along the video also stops it.
    private func fallSilent() {
        silence?.cancel()
        silence = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await PlayingSound.giveBack() }
        }
    }

    // MARK: - The row that shows it

    /// Puts the player into `host`, which is on the screen now.
    func show(in host: UIView) {
        guard let player, let parent = host.controller else { return }
        leaving?.cancel()
        let page = page ?? makePage(for: player)
        self.page = page
        if page.viewIfLoaded?.superview !== host || page.parent !== parent {
            page.leaveParent()
            parent.addChild(page)
            page.view.frame = host.bounds
            page.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(page.view)
            page.didMove(toParent: parent)
        }
        if goesOn {
            goesOn = false
            player.play()
        }
    }

    /// `host` left the screen. The list also takes a row away for a moment to put it back.
    func hide(from host: UIView) {
        guard !isFullScreen, page?.viewIfLoaded?.superview === host else { return }
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let player else { return }
            goesOn = !isStanding
            player.pause()
        }
    }

    private func makePage(for player: AVPlayer) -> AVPlayerViewController {
        let page = AVPlayerViewController()
        page.player = player
        // The row's first picture shows through until the video has one.
        page.view.backgroundColor = .clear
        page.delegate = self
        // It needs an app that may play while another one is in front, which Papo is not yet.
        page.allowsPictureInPicturePlayback = false
        // A clip in a chat is nothing for the lock screen.
        page.updatesNowPlayingInfoCenter = false
        // On a video that stands still, holding it would open a menu for what is seen in it, and not
        // the message's.
        page.allowsVideoFrameAnalysis = false
        return page
    }
}

extension PlayingVideo.ID {
    /// Nil for one that the server gives to nobody.
    fileprivate init?(_ video: FfiAttachment, of account: OpenAccount) {
        guard let id = video.id else { return nil }
        self.init(account: account.id, attachment: id)
    }
}

extension PlayingVideo: @preconcurrency AVPlayerViewControllerDelegate {
    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willBeginFullScreenPresentationWithAnimationCoordinator coordinator:
            any UIViewControllerTransitionCoordinator
    ) {
        isFullScreen = true
        coordinator.animate(alongsideTransition: nil) { transition in
            if transition.isCancelled { self.isFullScreen = false }
        }
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willEndFullScreenPresentationWithAnimationCoordinator coordinator:
            any UIViewControllerTransitionCoordinator
    ) {
        let wasUnderway = !isStanding
        coordinator.animate(alongsideTransition: nil) { transition in
            guard !transition.isCancelled else { return }
            self.isFullScreen = false
            // Its row says already that it failed, and has no place for it.
            guard self.failure == nil else { return }
            if playerViewController.viewIfLoaded?.window == nil {
                // Its row went in the meantime.
                self.close()
            } else if wasUnderway {
                // iOS stops it on the way back.
                self.player?.play()
            }
        }
    }
}

extension UIViewController {
    fileprivate func leaveParent() {
        guard parent != nil else { return }
        willMove(toParent: nil)
        view.removeFromSuperview()
        removeFromParent()
    }
}

extension UIView {
    /// The one that UIKit takes this view for a part of.
    fileprivate var controller: UIViewController? {
        var next = next
        while let responder = next {
            if let controller = responder as? UIViewController { return controller }
            next = responder.next
        }
        return nil
    }
}
