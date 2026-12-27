//! One role: its name, its colour, what it gives, who has it, and its end.

import PapoFFI
import PapoModel
import SwiftUI

struct RolePage: View {
    let role: FfiServerRole
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var saving = ChangeSaving<RoleChange>()
    @State private var panel: Panel?

    private enum Panel: Identifiable {
        case name, deletion

        var id: Self { self }
    }

    var body: some View {
        SettingsPage(name: role.name) {
            if let grants = role.grants {
                Section {
                    name
                    colour
                }
                Section("Permissions") {
                    ForEach(rolePermissions(), id: \.self) { permission in
                        RolePermissionRow(
                            permission: permission, isGiven: grants.contains(permission),
                            role: id, saving: saving, account: account)
                    }
                }
            } else {
                Section {
                    // A change sends all of them, and would take away what nobody knows of.
                    Text("This role’s permissions aren’t known yet, so it can’t be changed here.")
                        .foregroundStyle(Color.papoMuted)
                        .settingsRow()
                }
            }
            Section { holders }
            Section { deletion }
        }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .sheet(item: $panel) { panel in view(panel) }
    }

    private var id: String { role.label.id }

    private func save(_ change: RoleChange) { saving.save(change, of: account, in: model) }

    @ViewBuilder private func view(_ panel: Panel) -> some View {
        switch panel {
        case .name:
            NamePanel(
                "Role name", field: "Role name", name: role.label.name ?? "", limit: .roleName,
                identifier: "role-name"
            ) { save(.name(role: id, $0)) }
        case .deletion:
            Confirmation(
                question: String(localized: "Delete \(role.name)?"),
                detail: String(
                    localized:
                        "This removes the role from everyone and deletes its channel rules."),
                action: "Delete role"
            ) { save(.delete(role: id)) }
        }
    }

    // MARK: - Rows

    private var name: some View {
        let part = RoleChange.Part.name(role: id)
        let isChanging = account.roles.isChanging(part)
        return ChangeRow(part: part, saving: saving, account: account) {
            Button {
                panel = .name
            } label: {
                ChangeRowLabel(
                    name: String(localized: "Name"), line: role.name, icon: "edit",
                    isChanging: isChanging)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("role-row-name")
        }
        .disabled(isChanging)
        .settingsRow()
    }

    private var colour: some View {
        let part = RoleChange.Part.colour(role: id)
        let isChanging = account.roles.isChanging(part)
        return ChangeRow(part: part, saving: saving, account: account) {
            RoleColourField(colour: role.label.rgb, isChanging: isChanging) {
                save(.colour(role: id, $0))
            }
        }
        .disabled(isChanging)
        .settingsRow()
    }

    private var holders: some View {
        let count = account.people.roleHolderCounts()[id] ?? 0
        return NavigationLink(value: Page.role(id, .holders, account: account.id)) {
            SettingsLabel(
                String(localized: "People with this role"),
                line: String(localized: "\(count) people"), icon: "members")
        }
        .settingsRow()
        .accessibilityIdentifier("role-people")
    }

    private var deletion: some View {
        let part = RoleChange.Part.existence(role: id)
        let isChanging = account.roles.isChanging(part)
        return ChangeRow(part: part, saving: saving, account: account) {
            Button {
                panel = .deletion
            } label: {
                HStack(spacing: 12) {
                    Text("Delete role").foregroundStyle(Color.papoDangerText)
                    Spacer(minLength: 0)
                    if isChanging { ProgressView().accessibilityLabel("Saving…") }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("delete-role")
        }
        .disabled(isChanging)
        .settingsRow()
    }
}

/// The switch of one permission, which stands where it was put while the server has not answered.
private struct RolePermissionRow: View {
    let permission: FfiRolePermission
    let isGiven: Bool
    let role: String
    let saving: ChangeSaving<RoleChange>
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        let part = RoleChange.Part.permission(role: role, permission)
        let isChanging = account.roles.isChanging(part)
        ChangeRow(part: part, saving: saving, account: account) {
            Toggle(isOn: isOn) {
                HStack(spacing: 12) {
                    SettingsLabel(permission.name, line: permission.line)
                    Spacer(minLength: 0)
                    if isChanging { ProgressView().accessibilityLabel("Saving…") }
                }
            }
            .accessibilityIdentifier("role-permission")
        }
        .disabled(isChanging)
        .settingsRow()
    }

    private var isOn: Binding<Bool> {
        Binding {
            isGiven
        } set: { isGiven in
            saving.save(
                .permission(role: role, permission, isGiven: isGiven), of: account, in: model)
        }
    }
}
