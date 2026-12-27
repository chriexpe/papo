//! Who may do what in a channel: everyone while it lists no role, and only the roles on its list otherwise.

import PapoFFI
import PapoModel
import SwiftUI

struct ChannelAccess: View {
    let channel: FfiChannelItem
    let account: OpenAccount
    let saving: ChangeSaving<ChannelChange>
    let save: (ChannelChange) -> Void
    /// Asks first.
    let remove: (FfiRoleLabel) -> Void

    private var channels: ChannelManagement { account.channelManagement }

    var body: some View {
        Section {
            if channel.access.isEmpty {
                SettingsLabel(
                    String(localized: "Everyone can read, write and join"),
                    line: String(localized: "Deleting others’ messages needs a role")
                )
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("channel-open")
                .settingsRow()
            }
            addition
        } header: {
            Text("Access")
        }
        ForEach(listed, id: \.id) { role in rights(of: role) }
    }

    /// Those on the channel's list, in the order of the server's roles. One that the app does not know
    /// comes last: it limits the channel too, and can be taken off.
    private var listed: [FfiRoleLabel] {
        let roles = account.roles.all.map(\.label)
        let ids = channel.access.map(\.roleId)
        let unknown = ids.filter { id in !roles.contains { $0.id == id } }
        return roles.filter { ids.contains($0.id) }
            + unknown.map { FfiRoleLabel(id: $0, name: nil, color: nil, rgb: nil) }
    }

    // MARK: - One more role

    @ViewBuilder private var addition: some View {
        let ids = Set(channel.access.map(\.roleId))
        let others = account.roles.all.map(\.label).filter { !ids.contains($0.id) }
        let part = ChannelChange.Part.newRole(channel: channel.id)
        let isFirst = ids.isEmpty
        if !others.isEmpty {
            ChangeRow(part: part, saving: saving, account: account) {
                Menu {
                    ForEach(others, id: \.id) { role in
                        Button {
                            save(.newRole(role.id, channel: channel.id))
                        } label: {
                            Text(verbatim: role.shownName)
                        }
                    }
                } label: {
                    ChangeRowLabel(
                        name: isFirst
                            ? String(localized: "Limit to roles…")
                            : String(localized: "Add a role…"),
                        line: String(localized: "Only the roles you list get in"), icon: "plus",
                        isChanging: channels.isChanging(part))
                }
                // The words of a menu's button are drawn as a link.
                .tint(.primary)
                .accessibilityIdentifier("add-channel-role")
            }
            .disabled(channels.isChanging(part))
            .settingsRow()
        }
    }

    // MARK: - A role on the list

    private func rights(of role: FfiRoleLabel) -> some View {
        Section {
            ForEach(ChannelRight.all(in: channel.kind), id: \.self) { right in
                toggle(right, of: role)
            }
            removal(of: role)
        } header: {
            HStack(spacing: 8) {
                RoleDot(colour: role.rgb)
                Text(verbatim: role.shownName)
            }
        }
    }

    private func toggle(_ right: ChannelRight, of role: FfiRoleLabel) -> some View {
        let part = ChannelChange.Part.right(right, role: role.id, channel: channel.id)
        return ChangeRow(part: part, saving: saving, account: account) {
            AwaitedControl(isChanging: channels.isChanging(part)) {
                Toggle(isOn: isGranted(right, to: role)) { Text(verbatim: right.name) }
                    // Every role has the same switches.
                    .accessibilityLabel(Text(verbatim: "\(right.name), \(role.shownName)"))
                    .accessibilityIdentifier("channel-right-\(right)")
            }
        }
        .settingsRow()
    }

    private func isGranted(_ right: ChannelRight, to role: FfiRoleLabel) -> Binding<Bool> {
        Binding {
            channel.access.first { $0.roleId == role.id }?[right] ?? false
        } set: { isGranted in
            save(.right(right, isGranted, role: role.id, channel: channel.id))
        }
    }

    private func removal(of role: FfiRoleLabel) -> some View {
        let part = ChannelChange.Part.roleRemoval(role.id, channel: channel.id)
        return ChangeRow(part: part, saving: saving, account: account) {
            DangerRow(
                name: String(localized: "Remove from this channel"),
                isChanging: channels.isChanging(part)
            ) { remove(role) }
            .accessibilityLabel("Remove \(role.shownName) from this channel")
            .accessibilityIdentifier("remove-channel-role")
        }
        .settingsRow()
    }
}

extension FfiRoleLabel {
    var shownName: String { name ?? String(localized: "Unnamed") }
}
