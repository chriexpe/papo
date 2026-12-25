//! When a sound, a video and what is about to be shared end: with the conversation they were started
//! in, and what plays also with its message. A file or a video that fills the screen takes the page
//! out of the window as well, but only for a while, and ends nothing.

import PapoModel
import SwiftUI

extension View {
    /// `window` is the one that shows. `isOpen` is false once the conversation closed under the
    /// reader, whose page stays.
    func endsMedia(in window: ConversationWindow?, isOpen: Bool) -> some View {
        modifier(EndingMedia(window: window, isOpen: isOpen))
    }
}

private struct EndingMedia: ViewModifier {
    let window: ConversationWindow?
    let isOpen: Bool

    @Environment(AppModel.self) private var model
    @State private var absence = Absence()
    /// Where the page is, which is where the person was when it first showed.
    @State private var position: Navigation.Position?
    /// What played already when the page came into sight below another one, which it belongs to.
    @State private var playingAbove: [String] = []

    func body(content: Content) -> some View {
        content
            .onChange(of: isOpen) { _, isOpen in
                // Below another page nothing of this one plays any more.
                if !isOpen, isLastPage { model.closeMedia() }
            }
            .task(id: lookup) { await endWithMessage() }
            .onAppear(perform: enter)
            .onDisappear(perform: leave)
    }

    /// Whether no other page took this one's place, whatever lies over both.
    private var isLastPage: Bool { position == model.navigation.position }

    /// The messages in which something plays.
    private var playing: [String] {
        [model.sound.messageId, model.video.messageId, model.provider.place?.messageId]
            .compactMap(\.self)
    }

    /// The messages in which something plays, and when to look for them again.
    private struct Lookup: Equatable {
        let messageIds: [String]
        let window: SubjectLookup
    }

    /// Nil while nothing plays.
    private var lookup: Lookup? {
        let messageIds = playing
        guard !messageIds.isEmpty else { return nil }
        return Lookup(messageIds: messageIds, window: SubjectLookup(window))
    }

    /// The button that stops a sound goes with its row, also when somebody else deletes the message.
    private func endWithMessage() async {
        guard let window, let lookup else { return }
        for id in lookup.messageIds {
            guard await window.wasDeleted(id) else { continue }
            // Another one may play by now.
            if id == model.sound.messageId { model.sound.close() }
            if id == model.video.messageId { model.video.close() }
            if id == model.provider.place?.messageId { model.provider.close() }
        }
    }

    private func enter() {
        absence.end()
        let own = position ?? model.navigation.position
        position = own
        playingAbove = own == model.navigation.position ? [] : playing
    }

    private func leave() {
        // The page was seen only while somebody began to swipe back to it, and thought better of it.
        if !isLastPage, !playing.isEmpty, playing == playingAbove { return }
        // A panel can still be closing over the conversation that was opened from it.
        guard isLastPage, model.isCovered else { return model.closeMedia() }
        // Nobody can reach its button now.
        model.sound.pause()
        absence.begin(in: model)
    }
}

/// A page that something covers comes back, or it went for good under it, as when its account was
/// signed out meanwhile. SwiftUI does not tell a page that is already away.
private final class Absence {
    private var waiting: Task<Void, Never>?

    func begin(in model: AppModel) {
        waiting?.cancel()
        waiting = Task {
            while model.isCovered {
                guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            }
            // The page is back before the cover is all gone. This is for a busy iPhone.
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            model.closeMedia()
        }
    }

    func end() { waiting?.cancel() }
}

extension AppModel {
    /// Whether something lies over all of the app's pages.
    fileprivate var isCovered: Bool { video.isFullScreen || UIViewController.coversPages }
}
