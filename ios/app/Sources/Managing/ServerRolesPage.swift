//! The roles of a server: a new one, and the way to each that there is.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerRolesPage: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var saving = ChangeSaving<RoleChange>()
    @State private var isNaming = false

    var body: some View {
        let roles = account.roles.all
        let holders = account.people.roleHolderCounts()
        SettingsPage(name: ManagingPage.roles.name) {
            Section { create }
            Section {
                ForEach(roles, id: \.label.id) { role in
                    NavigationLink(value: Page.role(role.label.id, .role, account: account.id)) {
                        RoleLabel(role: role, holders: holders[role.label.id] ?? 0)
                    }
                    .settingsRow()
                    .accessibilityIdentifier("role")
                }
                // An empty list means nothing before the server was ever heard from.
                if roles.isEmpty, account.facts.server != nil {
                    Text("No roles yet. Roles control permissions and nickname colours.")
                        .foregroundStyle(Color.papoMuted)
                        .settingsRow()
                        .accessibilityIdentifier("no-roles")
                }
            }
        }
        .animation(.smooth, value: roles.map(\.label.id))
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .sheet(isPresented: $isNaming) {
            NamePanel(
                "Create role", field: "Role name", name: "", limit: .roleName,
                identifier: "role-name"
            ) {
                saving.save(.create(name: $0), of: account, in: model)
            }
        }
    }

    private var create: some View {
        let isChanging = account.roles.isChanging(.newRole)
        return ChangeRow(part: .newRole, saving: saving, account: account) {
            Button {
                isNaming = true
            } label: {
                ChangeRowLabel(
                    name: String(localized: "Create role"), line: nil, icon: "plus",
                    isChanging: isChanging)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("create-role")
        }
        .disabled(isChanging)
        .settingsRow()
    }
}

private struct RoleLabel: View {
    let role: FfiServerRole
    let holders: Int

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(role.label.rgb.map { Color(chosenMark: $0) } ?? .papoMuted)
                .frame(width: 14, height: 14)
                .padding(5)
                .accessibilityHidden(true)
            SettingsLabel(role.name, line: String(localized: "\(holders) people"))
        }
    }
}

extension FfiServerRole {
    var name: String { label.name ?? String(localized: "Unnamed") }
}
