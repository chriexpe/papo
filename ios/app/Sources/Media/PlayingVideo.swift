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
    enum Failure {
        /// It can be tried again.
        case passing
        /// The iPhone never plays it.
        case lasting
    }

    /// Which one it is. Nil while there is none.
    private(set) var video: PlayableVideo?
    /// The message it plays in. The same file can be in two: a page's video belongs to its address.
    private(set) var messageId: String?
    /// Why it stopped for good. It waits to be played again or closed then.
    private(set) var failure: Failure?
    /// False while it stands still, by whomever.
    private(set) var isPlaying = false

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var item: AVPlayerItem?
    @ObservationIgnored private var stream: StreamedAsset?
    @ObservationIgnored private var watches: [NSKeyValueObservation] = []
    @ObservationIgnored private var breakWatch: (any NSObjectProtocol)?
    /// Apple's player with its buttons in the row. Where it is wide enough, one of them fills the screen.
    @ObservationIgnored private var page: AVPlayerViewController?
    /// The row's player fills the screen.
    @ObservationIgnored private var hasGrown = false
    /// It is on its way back from there.
    @ObservationIgnored private var isShrinking = false
    /// Another player that fills the screen in place of the row's.
    @ObservationIgnored private var wholeScreen: AVPlayerViewController?
    /// It was closed while it filled the screen.
    @ObservationIgnored private var endsAfterwards = false
    /// Whether it goes on by itself once a row shows it again.
    @ObservationIgnored private var goesOn = false
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// Where those that were left before their end go on, for as long as the app runs.
    @ObservationIgnored private var places: [PlayableVideo: CMTime] = [:]

    /// Whether it is this one, playing or not.
    func isAbout(_ video: PlayableVideo?, in messageId: String?) -> Bool {
        video != nil && video == self.video && messageId == self.messageId
    }

    /// Plays this one, where it was left, and ends the one before. Also tries a failed one again.
    func play(_ video: PlayableVideo, in messageId: String?, from session: FfiSession) {
        // Whoever starts one sees its row, so that no other fills the screen any more. `fillScreen`
        // may not have noticed yet.
        leaveWholeScreen()
        hasGrown = false
        close()
        let stream = StreamedAsset(video, from: session)
        let item = AVPlayerItem(asset: stream.asset)
        let player = AVPlayer(playerItem: item)
        // Papo goes on running there while a call does.
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        (self.video, self.messageId) = (video, messageId)
        (self.stream, self.item, self.player) = (stream, item, player)
        watch(player, item)
        if let place = places[video] { player.seek(to: place) }
        PlayingSound.begin(self)
        player.play()
    }

    /// Ends it and lets go of its download, for which every other player of the file waits. One that
    /// fills the screen ends when the person closes it, and not before their eyes.
    func close() {
        guard video != nil else { return }
        if isFullScreen {
            endsAfterwards = true
            return
        }
        if failure == nil { keepPlace() }
        player?.pause()
        page?.player = nil
        page?.leaveParent()
        stream?.close()
        leaving?.cancel()
        breakWatch.map(NotificationCenter.default.removeObserver)
        (video, messageId, failure) = (nil, nil, nil)
        (isPlaying, goesOn, endsAfterwards) = (false, false, false)
        (player, item, stream, page) = (nil, nil, nil, nil)
        (watches, breakWatch) = ([], nil)
        PlayingSound.end(self)
    }

    /// Remembers where to go on, which is nowhere at the start and at the end.
    private func keepPlace() {
        guard let video, let player, let item else { return }
        let place = player.currentTime()
        let hasBegun = place.isNumeric && place > .zero
        // One that ended before it could begin still goes on where it was left before.
        guard hasBegun || item.status == .readyToPlay else { return }
        places[video] = hasBegun && place < item.duration ? place : nil
    }

    /// Whether it fills the screen, also while it comes back from there.
    var isFullScreen: Bool { hasGrown || wholeScreen != nil }

    /// Whether the screen that it fills may turn with the phone. No more once it is on its way back: the
    /// page under it is upright from the first moment on, and so never laid out anew.
    var mayTurn: Bool {
        guard isFullScreen, !isShrinking else { return false }
        if let wholeScreen {
            // It is noticed a moment later that this one is gone.
            return wholeScreen.presentingViewController != nil && !wholeScreen.isBeingDismissed
        }
        return page?.presentedViewController?.isBeingDismissed != true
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
        if isStanding { PlayingSound.end(self) } else { PlayingSound.begin(self) }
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
        let page = makePlayer(for: player)
        // The row's first picture shows through until the video has one.
        page.view.backgroundColor = .clear
        page.delegate = self
        return page
    }

    // MARK: - The whole screen

    /// For a row that is too narrow for Apple's own button. Only one player at a time can show the
    /// video, so the row's lets go of it until this one is closed.
    func fillScreen() {
        guard let player, let page, let parent = page.parent, !isFullScreen else { return }
        let wholeScreen = makePlayer(for: player)
        wholeScreen.modalPresentationStyle = .fullScreen
        self.wholeScreen = wholeScreen
        let place = standingPlace
        page.player = nil
        ScreenTurning.video = self
        parent.present(wholeScreen, animated: true) {
            self.goBack(to: place)
            // For a phone that was held sideways already.
            ScreenTurning.update()
        }
        // UIKit tells nobody when the person closes it, so this looks.
        Task {
            var isUnderway = !isStanding
            while wholeScreen.presentingViewController != nil {
                // iOS stops it on the way back.
                if !wholeScreen.isBeingDismissed { isUnderway = !isStanding }
                try? await Task.sleep(for: .milliseconds(100))
            }
            // Another one plays already.
            guard wholeScreen === self.wholeScreen else { return }
            leaveWholeScreen()
            ScreenTurning.update()
            returnToRow(isUnderway: isUnderway)
        }
    }

    /// The row's player shows the video again.
    private func leaveWholeScreen() {
        let place = standingPlace
        wholeScreen?.player = nil
        wholeScreen = nil
        page?.player = player
        goBack(to: place)
    }

    /// Nil while the video plays.
    private var standingPlace: CMTime? { isStanding ? player?.currentTime() : nil }

    /// iOS takes a video that stands still back to its last whole picture, which can be seconds before,
    /// when another player gets it.
    private func goBack(to place: CMTime?) {
        guard let place, isStanding else { return }
        player?.seek(to: place, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// The video is back from the whole screen.
    private func returnToRow(isUnderway: Bool) {
        if endsAfterwards { return close() }
        // Its row says already that it failed, and has no place for it.
        guard failure == nil else { return }
        if page?.viewIfLoaded?.window != nil {
            if isUnderway { player?.play() }
        } else {
            // The whole screen took the rows out of the window, and they may still be on their way back,
            // or newer ones took this one's place. It waits for its row as after `hide`.
            goesOn = isUnderway
            player?.pause()
        }
    }

    private func makePlayer(for player: AVPlayer) -> AVPlayerViewController {
        let page = AVPlayerViewController()
        page.player = player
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

extension PlayingVideo: SoundSource {
    var soundMode: AVAudioSession.Mode { .moviePlayback }

    /// Not even its own row lets it go on by itself then.
    func pause() {
        goesOn = false
        player?.pause()
    }
}

extension PlayingVideo: @preconcurrency AVPlayerViewControllerDelegate {
    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willBeginFullScreenPresentationWithAnimationCoordinator coordinator:
            any UIViewControllerTransitionCoordinator
    ) {
        (hasGrown, isShrinking) = (true, false)
        ScreenTurning.video = self
        coordinator.animate(alongsideTransition: nil) { transition in
            if transition.isCancelled { self.hasGrown = false }
            ScreenTurning.update()
        }
    }

    func playerViewController(
        _ playerViewController: AVPlayerViewController,
        willEndFullScreenPresentationWithAnimationCoordinator coordinator:
            any UIViewControllerTransitionCoordinator
    ) {
        let wasUnderway = !isStanding
        isShrinking = true
        coordinator.animate(alongsideTransition: nil) { transition in
            self.isShrinking = false
            defer { ScreenTurning.update() }
            // Not for another one that plays already.
            guard !transition.isCancelled, self.hasGrown else { return }
            self.hasGrown = false
            // iOS stops it on the way back.
            self.returnToRow(isUnderway: wasUnderway)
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
