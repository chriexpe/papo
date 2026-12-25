//! The reactions to the messages of one conversation: what its rows and menus can do about them, the
//! panel that shows who reacted and the one with every emoji, and saying so when one did not go.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class ConversationReactions {
    fileprivate struct Shown: Identifiable {
        let message: MessageRow
        let emoji: FfiReactionEmoji

        var id: String { message.id }
    }

    /// Whose people the panel shows; nil while it is closed.
    fileprivate var shown: Shown?
    /// What the emoji chosen in the panel with all of them is for; nil while that is closed.
    fileprivate var choosing: MessageRow?
    /// Whose profile shows in the panel; nil while it shows its list.
    fileprivate var person: String?
    fileprivate let pictures = QuickPictures()

    /// `standing` is that of the conversation with `person`, who is nil in a channel.
    func actions(
        of account: OpenAccount, with person: String?, allowances: MessageAllowances,
        standing: DirectStanding, outcomes: Outcomes
    ) -> ReactionActions {
        ReactionActions(
            quick: { [pictures] in pictures.reactions(of: account) },
            mayToggle: { reaction in
                standing.barrier(with: person) == nil && allowances.mayToggle(reaction)
            },
            toggle: { emoji, message in
                outcomes.tellIfRefused {
                    try await account.session.toggleReaction(emoji, on: message)
                }
            },
            choose: { [weak self] message in self?.choosing = message },
            view: { [weak self] message, emoji in
                guard let emoji = emoji ?? message.reactions.first?.emoji else { return }
                self?.person = nil
                self?.shown = Shown(message: message, emoji: emoji)
            })
    }
}

extension View {
    /// Shows and tells what `reactions` cannot by itself. `window` is the one on the screen.
    func messageReactions(
        _ reactions: ConversationReactions, in channelId: String, of account: OpenAccount,
        window: ConversationWindow?, actions: ReactionActions, talkingTo: String?
    ) -> some View {
        modifier(
            MessageReactions(
                reactions: reactions, channelId: channelId, account: account, window: window,
                actions: actions, talkingTo: talkingTo))
    }
}

private struct MessageReactions: ViewModifier {
    let reactions: ConversationReactions
    let channelId: String
    let account: OpenAccount
    let window: ConversationWindow?
    let actions: ReactionActions
    /// The other person of a direct conversation, whose profile needs no way to it.
    let talkingTo: String?

    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        @Bindable var reactions = reactions
        content
            .sheet(item: $reactions.shown) { shown in
                ReactorsPanel(
                    row: current(shown.message) ?? shown.message, emoji: shown.emoji,
                    account: account, actions: actions, person: $reactions.person,
                    talkingTo: talkingTo
                ) { reactions.shown = nil }
            }
            .sheet(item: $reactions.choosing) { message in
                ReactionEmojiPanel(account: account) { emoji in
                    reactions.choosing = nil
                    let message = current(message) ?? message
                    model.outcomes.tellIfRefused {
                        try await account.session.addReaction(emoji, on: message)
                    }
                }
            }
            .onChange(of: nobodyIsLeft) { _, nobodyIsLeft in
                if nobodyIsLeft { reactions.shown = nil }
            }
            .onChange(of: reactions.choosing.map(isGone) ?? false) { _, isGone in
                if isGone { reactions.choosing = nil }
            }
            .onChange(of: account.ownReactions.refusals[channelId]) {
                model.outcomes.reportRefusedReaction()
            }
            .task(id: reactions.pictures.needed(by: account, scale: scale)) {
                await reactions.pictures.prepare(
                    for: account, from: model.pictures, scale: scale)
            }
    }

    /// Nil when the message is not in the window any more.
    private func current(_ message: MessageRow) -> MessageRow? {
        window?.timeline.image?.rows.lazy.compactMap(\.message).first { $0.id == message.id }
    }

    /// Whether the message is gone, or the whole conversation. Not while it is read again.
    private func isGone(_ message: MessageRow) -> Bool {
        guard let timeline = window?.timeline else { return false }
        guard timeline.closedReason == nil else { return true }
        return timeline.image != nil && current(message) == nil
    }

    /// Whether the panel of those who reacted has nothing left to be about. Not while somebody looks
    /// at a profile, who then comes back to an empty list.
    private var nobodyIsLeft: Bool {
        guard reactions.person == nil, let shown = reactions.shown else { return false }
        return isGone(shown.message) || current(shown.message)?.reactions.isEmpty == true
    }
}

extension Outcomes {
    fileprivate func tellIfRefused(_ change: @escaping () async throws -> Void) {
        Task {
            do {
                try await change()
            } catch {
                reportRefusedReaction()
            }
        }
    }

    fileprivate func reportRefusedReaction() {
        report(String(localized: "Couldn’t react to the message."))
    }
}
