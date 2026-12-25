//! What the rows and menus of a conversation can ask for, handed to whoever carries it out. What moves
//! the page itself stays the page's.

import PapoFFI
import PapoModel
import SwiftUI

struct ConversationActions {
    /// What only the page can do.
    struct Page {
        /// Goes somewhere in the conversation.
        let go: (_ travel: () -> Void) -> Void
        let showPerson: (_ userId: String) -> Void
        /// Gives the field the focus, for writing about `subject`.
        let startWriting: (_ subject: String?) -> Void
        /// Asks before it deletes the message.
        let delete: (_ message: MessageRow) -> Void
        /// Asks before it sends one again that may have arrived.
        let sendTwice: (_ message: UnconfirmedMessage) -> Void
        let openURL: OpenURLAction
    }

    let account: OpenAccount
    /// Whom a direct conversation is with.
    let person: String?
    let composer: Composer?
    let visit: ConversationVisit
    let allowances: MessageAllowances
    let standing: DirectStanding
    let pins: ConversationPins
    let reactions: ConversationReactions
    let cards: CardReader
    let model: AppModel
    let page: Page

    /// The list keeps the first that it gets. Only `person` is as it is now; everything else is looked
    /// up when it is asked for.
    var ofMessages: MessageActions {
        MessageActions(
            allowed: { message in
                guard standing.barrier(with: person) == nil else { return nil }
                return allowances.actions(for: message, pinned: pins.messages.holds(message.id))
            },
            reply: { message in
                composer?.answer(message, notifying: account.replyDefault.notifiesAuthor)
                page.startWriting(message.asOriginal?.wordsWhenAnswered(by: account))
            },
            edit: { message in
                composer?.startEditing(message)
                page.startWriting(String(localized: "Editing message"))
            },
            openOriginal: { messageId in page.go { visit.goToOriginal(messageId) } },
            openPerson: page.showPerson,
            openLink: { url in
                page.openURL(url) { isOpened in
                    guard !isOpened else { return }
                    model.outcomes.report(String(localized: "Couldn’t open this link."))
                }
            },
            cards: cards,
            saveVideos: { videos in
                model.outcomes.confirm(String(localized: "Saving…"))
                PictureSaving().save(
                    videos.map(MessageMedia.file), of: account, outcomes: model.outcomes)
            },
            share: { model.sharing.share($0, of: account, outcomes: model.outcomes) },
            sendAgain: { operation in
                switch operation.resending {
                case .safe: unsent.sendAgain(operation.id, accepting: .safe)
                case .mayDuplicate: page.sendTwice(UnconfirmedMessage(id: operation.id))
                // It went, or could not go any more, while its menu was open.
                case nil: break
                }
            },
            discard: { operation in unsent.discard(operation.id) },
            delete: page.delete,
            setPinned: { isPinned, message in
                pins.setPinned(isPinned, message, telling: model.outcomes)
            },
            reactions: reactions.actions(
                of: account, with: person, in: { visit.stage?.window }, allowances: allowances,
                standing: standing, outcomes: model.outcomes),
            changeAgain: { operation in unsent.changeAgain(operation.id) },
            gapNotice: { gap in
                let isOnline = account.facts.connection == .online
                return visit.stage?.window.notice(at: gap, isOnline: isOnline) ?? .none
            },
            showsLoading: { direction in
                visit.stage?.window.showsLoading(direction) ?? true
            },
            retryGap: { gap in visit.stage?.window.retry(gap) })
    }

    private var unsent: UnsentMessages {
        UnsentMessages(account: account, outcomes: model.outcomes)
    }
}
