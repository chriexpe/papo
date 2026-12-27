//! Writing the cards of a message anew that was sent.

import PapoModel
import SwiftUI

extension View {
    /// Opens the cards of the own message in `message` as soon as there is one.
    func editsCards(
        of message: Binding<MessageRow?>, in channelId: String, account: OpenAccount
    ) -> some View {
        modifier(EditsCards(message: message, channelId: channelId, account: account))
    }
}

private struct EditsCards: ViewModifier {
    @Binding var message: MessageRow?
    let channelId: String
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(item: $message) { message in
            CardsEditor(
                cards: message.writtenCards ?? [], account: account,
                canBeEmptied: !message.blocks.isEmpty || !message.attachments.isEmpty
            ) { save($0, of: message) }
        }
    }

    /// The outbox sends it, and its row says how far it is.
    private func save(_ cards: [WrittenCard], of message: MessageRow) {
        Task {
            do {
                try await account.session.replaceCards(
                    of: message, with: cards, channelId: channelId)
            } catch {
                model.outcomes.report(String(localized: "Couldn’t save your edit."))
            }
        }
    }
}
