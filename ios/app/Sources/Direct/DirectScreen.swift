//! Direct: the direct conversations of every account, in one list.

import PapoFFI
import PapoModel
import SwiftUI

struct DirectScreen: View {
    @Environment(AppModel.self) private var model
    @State private var people: PeopleShown?

    var body: some View {
        PlaceScreen {
            PlaceName("Direct")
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
                Notice("No direct messages yet", icon: "chat").padding(.top, 48)
            case .conversations(let conversations):
                ForEach(conversations, id: \.place) { conversation in
                    DirectRow(conversation: conversation) { people = $0 }
                }
            }
        }
        .peoplePanel($people)
    }

    private var trouble: ConnectionTrouble? {
        let open = model.accounts.accounts.compactMap { model.open[$0.id] }
        return ConnectionTrouble.shared(by: open.map(\.facts.connection))
    }
}
