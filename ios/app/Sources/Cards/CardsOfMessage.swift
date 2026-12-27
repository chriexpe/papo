//! Writing the cards of a message anew that was sent. What was written stays on the sheet until the outbox
//! has it.

import PapoModel
import SwiftUI

extension View {
    /// Opens the cards of the own message in `message` as soon as there is one. `window` is the one that
    /// shows.
    func editsCards(
        of message: Binding<HeldMessage?>, in window: ConversationWindow?, channelId: String,
        account: OpenAccount
    ) -> some View {
        sheet(item: message) { held in
            let row = held.row(in: window)
            CardsOfMessage(
                message: row, now: { held.row(in: window) }, channelId: channelId, account: account)
        }
    }
}

private struct CardsOfMessage: View {
    let now: () -> MessageRow
    let channelId: String
    let account: OpenAccount
    /// As it was when the sheet opened.
    @State private var before: MessageRow

    init(
        message: MessageRow, now: @escaping () -> MessageRow, channelId: String,
        account: OpenAccount
    ) {
        self.now = now
        self.channelId = channelId
        self.account = account
        _before = State(initialValue: message)
    }

    var body: some View {
        CardsEditor(
            cards: before.writtenCards ?? [], account: account,
            canBeEmptied: !before.blocks.isEmpty || !before.attachments.isEmpty
        ) { cards, _ in
            // From here on it is on its way, which its row shows.
            try await account.session.replaceCards(
                of: before, now: now(), with: cards, channelId: channelId)
        }
    }
}
