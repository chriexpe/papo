//! The reactions to the messages of one conversation: what its rows and menus can do about them, the
//! panel that shows who reacted and the one with every emoji, and saying so when one did not go.

import PapoFFI
import PapoModel
import SwiftUI

private var refusal: String { String(localized: "Couldn’t react to the message.") }

@Observable
final class ConversationReactions {
    fileprivate struct Shown: Identifiable {
        let held: HeldMessage
        let emoji: FfiReactionEmoji

        var id: String { held.id }
    }

    /// Whose people the panel shows; nil while it is closed.
    fileprivate var shown: Shown?
    /// What the emoji chosen in the panel with all of them is for; nil while that is closed.
    fileprivate var choosing: HeldMessage?
    /// Whose profile shows in the panel; nil while it shows its list.
    fileprivate var person: String?
    fileprivate let pictures = QuickPictures()

    /// `standing` is that of the conversation with `person`, who is nil in a channel. `window` gives the
    /// one on the screen.
    func actions(
        of account: OpenAccount, with person: String?,
        in window: @escaping () -> ConversationWindow?, allowances: MessageAllowances,
        standing: DirectStanding, outcomes: Outcomes
    ) -> ReactionActions {
        ReactionActions(
            quick: { [pictures] in pictures.reactions(of: account) },
            mayToggle: { reaction in
                standing.barrier(with: person) == nil && allowances.mayToggle(reaction)
            },
            toggle: { emoji, message in
                outcomes.attempt(orReport: refusal) {
                    try await account.session.toggleReaction(emoji, on: message)
                }
            },
            choose: { [weak self] message in
                self?.choosing = HeldMessage(message, in: window())
            },
            view: { [weak self] message, emoji in
                guard let emoji = emoji ?? message.reactions.first?.emoji else { return }
                self?.person = nil
                self?.shown = Shown(held: HeldMessage(message, in: window()), emoji: emoji)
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
                    row: shown.held.row(in: window) ?? shown.held.message, emoji: shown.emoji,
                    account: account, actions: actions, person: $reactions.person,
                    talkingTo: talkingTo
                ) { reactions.shown = nil }
            }
            .sheet(item: $reactions.choosing) { held in
                ReactionEmojiPanel(account: account) { emoji in
                    reactions.choosing = nil
                    let message = held.row(in: window) ?? held.message
                    model.outcomes.attempt(orReport: refusal) {
                        try await account.session.addReaction(emoji, on: message)
                    }
                }
            }
            .onChange(of: nobodyIsLeft) { _, nobodyIsLeft in
                if nobodyIsLeft { reactions.shown = nil }
            }
            .onChange(of: reactions.choosing?.isGone(from: window) ?? false) { _, isGone in
                if isGone { reactions.choosing = nil }
            }
            .onChange(of: account.ownReactions.refusals[channelId]) {
                model.outcomes.report(refusal)
            }
            .task(id: reactions.pictures.needed(by: account, scale: scale)) {
                await reactions.pictures.prepare(
                    for: account, from: model.pictures, scale: scale)
            }
    }

    /// Whether the panel of those who reacted has nothing left to be about. Not while somebody looks
    /// at a profile, who then comes back to an empty list.
    private var nobodyIsLeft: Bool {
        guard reactions.person == nil, let held = reactions.shown?.held else { return false }
        return held.isGone(from: window) || held.row(in: window)?.reactions.isEmpty == true
    }
}
