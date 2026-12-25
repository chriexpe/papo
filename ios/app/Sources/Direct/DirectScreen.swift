//! Direct: the direct conversations of every account, in one list, and the way to a new one.

import PapoFFI
import PapoModel
import SwiftUI

struct DirectScreen: View {
    @Environment(AppModel.self) private var model
    @State private var people: PeopleShown?
    @State private var isWritingNew = false

    var body: some View {
        PlaceScreen {
            HStack(spacing: 0) {
                PlaceName("Direct")
                // Without an account there is nobody to write to.
                if !openAccounts.isEmpty {
                    IconButton("new-message", "New message") { isWritingNew = true }
                        .accessibilityIdentifier("new-message")
                        .padding(.trailing, 5)
                }
            }
        } content: {
            if let trouble {
                // Every start connects first.
                WhenSlow {
                    ConnectionBanner(trouble: trouble) { model.accounts.reconnectAll() }
                }
            }
            switch model.direct.content(of: model.accounts, open: model.open) {
            case .loading:
                WhenSlow { ProgressView().frame(maxWidth: .infinity).padding(.top, 48) }
            case .waiting:
                WhenSlow {
                    Notice("Your direct messages will appear here.", icon: "chat")
                        .padding(.top, 48)
                }
            case .empty:
                Notice(
                    "No direct messages yet",
                    detail: "Start one with “New message”, or from someone’s profile.",
                    icon: "chat"
                )
                .padding(.top, 48)
            case .conversations(let conversations):
                ForEach(conversations, id: \.place) { conversation in
                    DirectRow(conversation: conversation) { people = $0 }
                }
            }
        }
        .peoplePanel($people)
        .sheet(isPresented: $isWritingNew) {
            NewMessagePanel(accounts: model.accounts, open: model.open) { isWritingNew = false }
        }
    }

    private var openAccounts: [OpenAccount] {
        model.accounts.accounts.compactMap { model.open[$0.id] }
    }

    private var trouble: ConnectionTrouble? {
        ConnectionTrouble.shared(by: openAccounts.map(\.facts.connection))
    }
}
