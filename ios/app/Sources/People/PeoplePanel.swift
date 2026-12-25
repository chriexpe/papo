//! The panel about people: everyone on a server, or one person at once. Whoever is chosen from the
//! list opens inside the same panel, so that there is never a panel over a panel.

import PapoFFI
import PapoModel
import SwiftUI

/// What the panel opens with.
struct PeopleShown: Identifiable {
    let account: OpenAccount
    /// Nil for everyone on the account's server.
    var person: String?
    /// The other person of the direct conversation under the panel, whose profile needs no way to it.
    var talkingTo: String?

    var id: String? { person }
}

extension View {
    /// Opens as soon as there is somebody in `shown`.
    func peoplePanel(_ shown: Binding<PeopleShown?>) -> some View {
        sheet(item: shown) { people in
            PeoplePanel(people: people) { shown.wrappedValue = nil }
        }
    }
}

private struct PeoplePanel: View {
    let people: PeopleShown
    /// Closes the panel. Inside of it `dismiss` leads only one page back.
    let close: () -> Void

    @Environment(AppModel.self) private var model

    private var account: OpenAccount { people.account }

    var body: some View {
        panel
            // The account can be signed out under the panel, and comes back as another one.
            .onChange(of: model.open[account.id] === account) { _, isOpen in
                if !isOpen { close() }
            }
    }

    @ViewBuilder private var panel: some View {
        if let person = people.person {
            Panel(title: Text(verbatim: account.people.shownName(of: person))) { profile(person) }
        } else {
            Panel(title: Text("People in \(server)")) {
                PeopleList(account: account)
                    .navigationDestination(for: String.self) { person in
                        profile(person)
                            .navigationTitle(Text(verbatim: account.people.shownName(of: person)))
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    PanelCloseButton(close: close)
                                }
                            }
                    }
            }
        }
    }

    private func profile(_ person: String) -> some View {
        ProfilePage(
            account: account, userId: person, isTalking: person == people.talkingTo, close: close)
    }

    private var server: String { model.serverName(of: account.id) ?? "" }
}

extension People {
    func shownName(of userId: String) -> String {
        name(of: userId) ?? String(localized: "Someone")
    }
}
