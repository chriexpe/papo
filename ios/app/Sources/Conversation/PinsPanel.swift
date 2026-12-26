//! The panel "Pinned messages": what is pinned in one conversation, the latest pin first. A tap goes
//! to the message, and a hold offers what can be done with it from here.

import PapoModel
import SwiftUI

struct PinsPanel: View {
    let pins: PinnedMessages
    /// The conversation, by its name.
    let place: String
    let account: OpenAccount
    let actions: MessageActions
    let open: (_ message: MessageRow) -> Void

    var body: some View {
        Panel(title: "Pinned messages") {
            content.navigationSubtitle(Text(verbatim: place))
        }
        // Again with each connection, as long as it is open: nothing of them is saved here.
        .task(id: account.facts.connection == .online) { await pins.refresh() }
    }

    @ViewBuilder private var content: some View {
        if let messages = pins.messages {
            if messages.isEmpty {
                Notice(
                    "No pinned messages yet",
                    detail:
                        "Important messages can be pinned here for everyone in this conversation.",
                    icon: "pin")
            } else {
                cards(messages)
            }
        } else if pins.hasFailed || account.facts.connection.trouble == .offline {
            Notice("Couldn’t load the pinned messages.") {
                LinkButton(name: "Retry", action: retry)
                    .accessibilityIdentifier("pins-retry")
            }
        } else {
            WhenSlow { ProgressView().accessibilityLabel("Loading pinned messages") }
                .frame(maxHeight: .infinity)
        }
    }

    private func retry() {
        // The pins are read as soon as there is a connection.
        if account.facts.connection.trouble != nil { try? account.session.reconnect() }
        Task { await pins.refresh() }
    }

    private func cards(_ messages: [MessageRow]) -> some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(messages) { message in
                    PinCard(message: message, account: account, actions: actions) {
                        open(message)
                    }
                }
            }
            .padding([.horizontal, .bottom], 16)
            .animation(.smooth(duration: 0.25), value: messages.map(\.id))
        }
        .setsPanelHeight()
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct PinCard: View {
    let message: MessageRow
    let account: OpenAccount
    let actions: MessageActions
    let open: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let names = account.people.names(
            of: message.text.mentioned, nobody: String(localized: "@unknown"))
        let menu = MessageMenu(
            row: message, names: names, account: account, actions: actions, isAmongPins: true)
        Button(action: open) {
            LoneMessage(message: message, account: account, showsDay: true)
                .background(Color.papoRow, in: shape)
                .clipShape(shape)
                .contentShape([.interaction, .contextMenuPreview], shape)
        }
        .buttonStyle(.plain)
        .contextMenu { MessageMenuItems(menu: menu).tint(.primary) }
        .accessibilityHint("Goes to the message in the conversation")
        .accessibilityActions { MessageSpokenActions(menu: menu) }
        .accessibilityIdentifier("pinned-message")
    }
}
