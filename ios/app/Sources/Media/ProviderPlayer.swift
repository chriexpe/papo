//! The provider's own player that is in a card, of which there is one at a time in the whole app: the
//! web view around it, and when it plays, stands still and ends. It lives here and not in its row,
//! because rows come and go. What its page may do is `ProviderPage`'s to say.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI
import WebKit

@Observable
final class ProviderPlayer: NSObject {
    /// The card it is in.
    struct Place: Hashable {
        let messageId: String?
        let previewId: String
    }

    /// Nil while there is none.
    private(set) var place: Place?
    /// Whether something of it shows already.
    var hasArrived: Bool { page?.hasArrived == true }
    /// It could not be loaded. It waits to be played again or closed then.
    private(set) var hasFailed = false

    /// What the page may do. Nil before the first one and once it failed or was closed.
    private var page: ProviderPage?
    @ObservationIgnored private var webView: WKWebView?
    /// Opens a page that the person tapped in it, which is not a part of the player.
    @ObservationIgnored var leadsOut: (_ page: URL) -> Void = { _ in }
    /// It played already, and so does not start any more by itself.
    @ObservationIgnored private var hasBegun = false
    @ObservationIgnored private(set) var soundMode = AVAudioSession.Mode.default
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?

    /// YouTube plays only for a page that says who shows it. This is Papo's name, and no address of a
    /// server, a person or anything on the web.
    private static let referrer = "https://io.github.chriexpe.papo/"

    /// Loads the player into this card, where it begins by itself if its provider lets it, and ends the
    /// one before.
    func play(_ player: FfiProviderPlayer, in place: Place) {
        close()
        self.place = place
        guard let address = URL(string: player.address()) else { return fail() }
        soundMode = player.snapshot().kind == .video ? .moviePlayback : .default
        page = ProviderPage(player)
        let webView = makeWebView()
        self.webView = webView
        var request = URLRequest(url: address)
        request.allHTTPHeaderFields = ["Referer": Self.referrer]
        webView.load(request)
        PlayingSound.begin(self)
        listen(to: webView)
    }

    /// Nothing that the provider stored is left afterwards.
    func close() {
        guard place != nil else { return }
        letGo()
        (place, hasFailed) = (nil, false)
    }

    private func fail() {
        letGo()
        hasFailed = true
    }

    private func letGo() {
        listening?.cancel()
        leaving?.cancel()
        // Its own whole screen would stay without it.
        webView?.closeAllMediaPresentations(completionHandler: nil)
        webView?.stopLoading()
        webView?.removeFromSuperview()
        (webView, page, hasBegun) = (nil, nil, false)
        PlayingSound.end(self)
    }

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Another one each time, in memory alone: no provider recognizes anyone by it.
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        // The tap on the card was the person's wish.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // It needs an app that may play while another one is in front, which Papo is not yet.
        configuration.allowsPictureInPictureMediaPlayback = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        // Holding a link would open a menu for it, and not the message's.
        webView.allowsLinkPreview = false
        // What the card shows of the video is seen until the page draws something.
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        // A finger that moves over it scrolls the messages, unless the page is larger than its room.
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // Else a tap on the clock would scroll neither it nor the messages.
        webView.scrollView.scrollsToTop = false
        return webView
    }

    /// WebKit tells nobody when a page begins to play or stops, so this looks. Only a change counts: an
    /// answer can be older than the pause that another sound just asked for.
    private func listen(to webView: WKWebView) {
        listening = Task { [weak self] in
            var isPlaying = false
            while (try? await Task.sleep(for: .milliseconds(500))) != nil {
                let wasPlaying = isPlaying
                isPlaying = await webView.requestMediaPlaybackState() == .playing
                guard let self, !Task.isCancelled else { return }
                guard isPlaying != wasPlaying else { continue }
                if isPlaying {
                    hasBegun = true
                    PlayingSound.begin(self)
                } else {
                    PlayingSound.end(self)
                }
            }
        }
    }

    // MARK: - The row that shows it

    /// Puts the player into `host`, which is on the screen now.
    func show(in host: UIView) {
        guard let webView else { return }
        leaving?.cancel()
        webView.setAllMediaPlaybackSuspended(false)
        guard webView.superview !== host else { return }
        webView.frame = host.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(webView)
    }

    /// `host` left the screen. The list also takes a row away for a moment to put it back.
    func hide(from host: UIView) {
        guard webView?.superview === host else { return }
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let webView else { return }
            // Standing still first, it does not go on by itself when it may play again.
            await webView.pauseAllMediaPlayback()
            guard !Task.isCancelled else { return }
            // One that still loads would begin where nobody sees it.
            await webView.setAllMediaPlaybackSuspended(true)
        }
    }
}

extension ProviderPlayer: SoundSource {
    func pause() {
        guard let webView else { return }
        // One that still loads would begin later, over whatever plays then.
        if webView.isLoading, !hasBegun { return close() }
        webView.pauseAllMediaPlayback()
    }
}

// MARK: - What the page wants

extension ProviderPlayer: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        let place: ProviderPage.Place =
            navigationAction.targetFrame.map { $0.isMainFrame ? .page : .frame } ?? .window
        let mayLoad = carryOut(
            page(in: webView)?.answer(
                to: navigationAction.request.url, in: place,
                isWanted: navigationAction.navigationType == .linkActivated,
                isDownload: navigationAction.shouldPerformDownload))
        return mayLoad ? .allow : .cancel
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        let response = navigationResponse.response as? HTTPURLResponse
        let disposition = response?.value(forHTTPHeaderField: "content-disposition") ?? ""
        let mayShow = carryOut(
            page(in: webView)?.answer(
                toResponseFrom: navigationResponse.response.url,
                in: navigationResponse.isForMainFrame ? .page : .frame,
                status: response?.statusCode,
                isFile: !navigationResponse.canShowMIMEType
                    || disposition.lowercased().hasPrefix("attachment")))
        return mayShow ? .allow : .cancel
    }

    /// Nil for one that was closed, whose last questions can still be on their way.
    private func page(in webView: WKWebView) -> ProviderPage? {
        webView === self.webView ? page : nil
    }

    /// Says whether WebKit may go on.
    private func carryOut(_ answer: ProviderPage.Answer?) -> Bool {
        switch answer {
        case .load: return true
        case .refuse, nil: break
        case .openOutside(let address): leadsOut(address)
        case .fail: fail()
        }
        return false
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if webView === self.webView { page?.hasArrived = true }
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        // Later ones leave the player as it is.
        if webView === self.webView, !hasArrived { fail() }
    }

    /// iOS ends the page of an app in the background when it needs the memory. The card can be played
    /// again then, as before.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === self.webView { close() }
    }
}

extension ProviderPlayer: WKUIDelegate {
    /// WebKit asks only after a tap in the page. No window opens here.
    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        _ = carryOut(
            page(in: webView)?.answer(to: navigationAction.request.url, in: .window, isWanted: true)
        )
        return nil
    }

    func webView(
        _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }

    func webView(
        _ webView: WKWebView,
        requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void
    ) {
        decisionHandler(.deny)
    }
}
