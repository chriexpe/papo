//! Whom the account blocks on this server, and taking that back.

import PapoFFI
import PapoModel
import SwiftUI

struct BlockedPeopleSettings: View {
    let account: OpenAccount

    var body: some View {
        let people = account.blocks.members
        SettingsPage(name: SettingsPlace.blockedPeople.name) {
            Section {
                ForEach(people, id: \.id) { person in
                    BlockedPersonRow(person: person, account: account).settingsRow()
                }
                // An empty list means nothing before the server was ever heard from.
                if people.isEmpty, account.facts.server != nil {
                    Text("You haven’t blocked anyone.")
                        .foregroundStyle(Color.papoMuted)
                        .settingsRow()
                        .accessibilityIdentifier("nobody-blocked")
                }
            } footer: {
                Text("People you block can’t send you direct messages.")
            }
        }
    }
}

/// Named by what the list of blocks says: whoever left the server is still in it.
private struct BlockedPersonRow: View {
    let person: FfiMemberItem
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var blocking = PersonBlocking()

    var body: some View {
        // Very large text leaves no room for a name and a button beside each other.
        let layout =
            textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                HStack(spacing: 12) {
                    Tile(
                        name: name, size: 36, picture: .userAvatar(user: person.id),
                        account: account)
                    SettingsLabel(name, line: person.username.map { "@" + $0 })
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("blocked-person")
                unblock
            }
            if let failed = blocking.failed {
                FeedbackLineView(
                    line: FeedbackLine(text: failed.problem, action: .tryAgain)
                ) { perform(failed) }
            }
        }
        // As the only buttons of a row in a list they would answer to the whole row.
        .buttonStyle(.borderless)
        .onAppear { blocking.appear() }
        .onDisappear { blocking.disappear() }
    }

    private var name: String {
        displayName(nickname: person.nickname, username: person.username)
            ?? String(localized: "Someone")
    }

    @ViewBuilder private var unblock: some View {
        if account.blocks.isChanging(person.id) {
            ProgressView().frame(minWidth: 44, minHeight: 44)
        } else {
            LinkButton(name: "Unblock") { perform(.unblock) }
                .accessibilityLabel("Unblock \(name)")
                .accessibilityIdentifier("unblock")
        }
    }

    private func perform(_ step: BlockingStep) {
        blocking.perform(step, on: person.id, by: account, in: model)
    }
}
