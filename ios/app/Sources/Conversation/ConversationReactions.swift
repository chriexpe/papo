//! The reactions to the messages of one conversation: what its menus can do about them, and saying so
//! when one did not go.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class ConversationReactions {
    fileprivate let pictures = QuickPictures()

    func actions(of account: OpenAccount, outcomes: Outcomes) -> ReactionActions {
        ReactionActions(
            quick: { [pictures] in pictures.reactions(of: account) },
            toggle: { emoji, message in
                Task {
                    do {
                        try await account.session.toggleReaction(emoji, on: message)
                    } catch {
                        outcomes.reportRefusedReaction()
                    }
                }
            })
    }
}

extension View {
    /// Does what `reactions` cannot by itself: gets its pictures, and tells of what was refused.
    func messageReactions(
        _ reactions: ConversationReactions, in channelId: String, of account: OpenAccount
    ) -> some View {
        modifier(
            MessageReactions(reactions: reactions, channelId: channelId, account: account))
    }
}

private struct MessageReactions: ViewModifier {
    let reactions: ConversationReactions
    let channelId: String
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        content
            .onChange(of: account.ownReactions.refusals[channelId]) {
                model.outcomes.reportRefusedReaction()
            }
            .task(id: reactions.pictures.needed(by: account, scale: scale)) {
                await reactions.pictures.prepare(
                    for: account, from: model.pictures, scale: scale)
            }
    }
}

extension Outcomes {
    fileprivate func reportRefusedReaction() {
        report(String(localized: "Couldn’t react to the message."))
    }
}
