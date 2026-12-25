//! What leads out of a message from its menu: its links, its videos and its files. It goes the same way
//! from a conversation and from a search.

import PapoFFI
import PapoModel
import SwiftUI

extension AppModel {
    /// The menu that asked has closed by then and cannot say that it did not work.
    func openLink(_ link: URL, with openURL: OpenURLAction) {
        openURL(link) { isOpened in
            guard !isOpened else { return }
            self.outcomes.report(String(localized: "Couldn’t open this link."))
        }
    }

    /// Puts them among the person's photos.
    func saveVideos(_ videos: [FfiAttachment], of account: OpenAccount) {
        outcomes.confirm(String(localized: "Saving…"))
        PictureSaving().save(videos.map(MessageMedia.file), of: account, outcomes: outcomes)
    }
}

extension MessageActions {
    /// For a message that shows outside of its conversation, where `cards` reads those of its links. A
    /// `MessageMenu` that `mayOnlyBeCopied` offers no more than this, so the rest is never asked for.
    static func leadingOut(
        of account: OpenAccount, in model: AppModel, openURL: OpenURLAction, cards: CardReader
    ) -> MessageActions {
        MessageActions(
            allowed: { _ in nil },
            reply: { _ in },
            edit: { _ in },
            openOriginal: { _ in },
            openPerson: { _ in },
            openLink: { url in model.openLink(url, with: openURL) },
            cards: cards,
            saveVideos: { videos in model.saveVideos(videos, of: account) },
            share: { files in
                model.sharing.share(files, of: account, outcomes: model.outcomes)
            },
            sendAgain: { _ in },
            discard: { _ in },
            delete: { _ in },
            setPinned: { _, _ in },
            reactions: ReactionActions(
                quick: { [] }, mayToggle: { _ in false }, toggle: { _, _ in }, choose: { _ in },
                view: { _, _ in }),
            changeAgain: { _ in },
            gapNotice: { _ in .none },
            showsLoading: { _ in false },
            retryGap: { _ in })
    }
}
