//! Who has a role: giving it to people and taking it from them.

import PapoFFI
import PapoModel
import SwiftUI

struct RoleHoldersPage: View {
    let role: FfiServerRole
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var saving = ChangeSaving<RoleChange>()
    @State private var search: MemberSearch

    init(role: FfiServerRole, account: OpenAccount) {
        (self.role, self.account) = (role, account)
        _search = State(initialValue: MemberSearch(account))
    }

    var body: some View {
        // Who is banned keeps their roles, and comes back with them.
        let people = search.found?.filter { $0.banned != true }
        SettingsPage(name: String(localized: "People with this role")) {
            MemberSearchField(query: $search.query)
            Section {
                rows(people?.filter(hasRole), none: "No one")
            } header: {
                Text(verbatim: role.name)
            }
            Section("Everyone else") {
                rows(people?.filter { !hasRole($0) }, none: "No one")
            }
        }
        .animation(.smooth, value: people?.filter(hasRole).map(\.id))
        .task { await search.follow() }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
    }

    private func hasRole(_ person: FfiMemberItem) -> Bool {
        person.roles.contains { $0.id == role.label.id }
    }

    @ViewBuilder private func rows(
        _ people: [FfiMemberItem]?, none: LocalizedStringKey
    ) -> some View {
        MemberRows(people: people, none: none) { person in
            let part = RoleChange.Part.holder(role: role.label.id, person: person.id)
            ChangeRow(part: part, saving: saving, account: account) {
                PersonActionRow(
                    person: person, account: account, identifier: "role-person"
                ) {
                    if account.roles.isChanging(part) {
                        ProgressView().frame(minWidth: 44, minHeight: 44)
                    } else {
                        button(for: person)
                    }
                }
            }
        }
    }

    @ViewBuilder private func button(for person: FfiMemberItem) -> some View {
        let id = role.label.id
        if hasRole(person) {
            LinkButton(name: "Remove") { save(.take(role: id, from: person.id)) }
                .accessibilityLabel("Take \(role.name) from \(person.shownName)")
                .accessibilityIdentifier("take-role")
        } else {
            LinkButton(name: "Add") { save(.give(role: id, to: person.id)) }
                .accessibilityLabel("Give \(role.name) to \(person.shownName)")
                .accessibilityIdentifier("give-role")
        }
    }

    private func save(_ change: RoleChange) { saving.save(change, of: account, in: model) }
}
