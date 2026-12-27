//! Who may be on a server: banning people and letting them back.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerPeoplePage: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var saving = ChangeSaving<BanChange>()
    @State private var search: MemberSearch
    @State private var asking: Question?
    @State private var shown: PeopleShown?

    /// Whether this person is really to be banned.
    private struct Question: Identifiable {
        let person: FfiMemberItem

        var id: String { person.id }
    }

    init(account: OpenAccount) {
        self.account = account
        _search = State(initialValue: MemberSearch(account))
    }

    var body: some View {
        let members = search.found?.filter { $0.banned != true }
        let banned = search.found?.filter { $0.banned == true }
        SettingsPage(name: ManagingPage.people.name) {
            MemberSearchField(query: $search.query)
            Section("Members") { rows(members) }
            Section("Banned") { rows(banned) }
        }
        .animation(.smooth, value: banned?.map(\.id))
        .task { await search.follow() }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .sheet(item: $asking) { question in confirmation(question.person) }
        .peoplePanel($shown)
    }

    private func rows(_ people: [FfiMemberItem]?) -> some View {
        MemberRows(people: people, none: "No one") { person in
            ChangeRow(part: person.id, saving: saving, account: account) {
                PersonActionRow(
                    person: person, account: account, identifier: "server-person",
                    open: { shown = PeopleShown(account: account, person: person.id) }
                ) { action(for: person) }
            }
        }
    }

    @ViewBuilder private func action(for person: FfiMemberItem) -> some View {
        if account.bans.isChanging(person.id) {
            ProgressView().frame(minWidth: 44, minHeight: 44)
        } else if person.banned == true {
            LinkButton(name: "Unban") { save(BanChange(person: person.id, isBanned: false)) }
                .accessibilityLabel("Unban \(person.shownName)")
                .accessibilityIdentifier("unban")
        } else {
            switch account.banBarrier(of: person.id) {
            case nil:
                LinkButton(name: "Ban") { asking = Question(person: person) }
                    .foregroundStyle(Color.papoDangerText)
                    .accessibilityLabel("Ban \(person.shownName)")
                    .accessibilityIdentifier("ban")
            case .isOwner: tag("Owner")
            case .isSelf: tag("You")
            case .unknownOwner: EmptyView()
            }
        }
    }

    private func tag(_ name: LocalizedStringKey) -> some View {
        Text(name).font(.subheadline).foregroundStyle(Color.papoMuted)
    }

    private func confirmation(_ person: FfiMemberItem) -> some View {
        Confirmation(
            question: String(localized: "Ban \(person.shownName)?"),
            detail: String(
                localized:
                    "They’re signed out and can’t come back until unbanned. Everyone who last connected from the same network is signed out too and can’t sign in from it while the ban lasts, you included if you share it."
            ),
            action: "Ban"
        ) { save(BanChange(person: person.id, isBanned: true)) }
    }

    private func save(_ change: BanChange) { saving.save(change, of: account, in: model) }
}
