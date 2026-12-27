//! What one channel or category is called and where it belongs, who may do what in it, and its end.

import PapoFFI
import PapoModel
import SwiftUI

/// Open for as long as the channel is there and the account that it was opened with may change it.
struct ManagedChannelScreen: View {
    let channelId: String
    let account: FfiAccountId

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let account = model.open[account] {
                // An account that signs in again is another one, with another session.
                ExistingChannel(channelId: channelId, account: account)
                    .id(ObjectIdentifier(account))
            } else {
                WithoutAccount(account: account, ground: .sidebar)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

private struct ExistingChannel: View {
    let channelId: String
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    /// Stays while the page leaves.
    @State private var last: FfiChannelItem?

    private var channel: FfiChannelItem? { account.channelManagement[channelId] }

    var body: some View {
        ZStack {
            if let shown = channel ?? last {
                ManagedChannelPage(channel: shown, account: account)
            } else {
                // Right after a new sign-in.
                SettingsPage(name: ManagingPage.channels.name) {
                    ProgressView()
                        .accessibilityLabel("Loading")
                        .frame(maxWidth: .infinity)
                        .settingsRow()
                }
            }
        }
        .onChange(of: channel, initial: true) { _, channel in
            if let channel { last = channel }
        }
        // Somebody may delete it or take the right away meanwhile.
        .onChange(of: account.channelManagement.isGone(channelId), initial: true) { _, isGone in
            if isGone { leave() }
        }
        .onChange(of: account.rights.forbids(.channels), initial: true) { _, isForbidden in
            if isForbidden { leave() }
        }
    }

    private func leave() {
        model.navigation.close(.managedChannel(channelId, account: account.id))
    }
}

private struct ManagedChannelPage: View {
    let channel: FfiChannelItem
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var saving = ChangeSaving<ChannelChange>()
    @State private var panel: Panel?

    private enum Panel: Identifiable {
        case name, topic, deletion
        case removal(FfiRoleLabel)

        var id: String {
            switch self {
            case .name: "name"
            case .topic: "topic"
            case .deletion: "deletion"
            case .removal(let role): role.id
            }
        }
    }

    private var channels: ChannelManagement { account.channelManagement }
    private var isCategory: Bool { channel.kind == .category }

    var body: some View {
        SettingsPage(name: channel.shownName) {
            Section {
                row(
                    .name(channel: channel.id), String(localized: "Name"), line: channel.shownName,
                    identifier: "channel-row-name"
                ) { panel = .name }
                if !isCategory {
                    row(
                        .topic(channel: channel.id), String(localized: "Topic"), line: topicLine,
                        identifier: "channel-row-topic"
                    ) { panel = .topic }
                    category
                }
            }
            if !isCategory {
                ChannelAccess(channel: channel, account: account, saving: saving, save: save) {
                    panel = .removal($0)
                }
            }
            Section { deletion }
        }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .sheet(item: $panel) { panel in view(panel) }
    }

    private func save(_ change: ChannelChange) { saving.save(change, of: account, in: model) }

    @ViewBuilder private func view(_ panel: Panel) -> some View {
        switch panel {
        case .name:
            ChannelNamePanel(
                kind: channel.kind, old: channel.name ?? "",
                others: channels.channels.filter { $0.id != channel.id }.compactMap(\.name)
            ) { save(.name($0, channel: channel.id)) }
        case .topic:
            ChannelTopicPanel(topic: channel.topic ?? "") {
                save(.topic($0, channel: channel.id))
            }
        case .deletion:
            Confirmation(
                question: String(localized: "Delete \(channel.shownName)?"),
                detail: isCategory
                    ? String(localized: "Its channels stay, outside any category.")
                    : String(
                        localized: "This permanently deletes the channel and its messages."),
                action: "Delete"
            ) { save(.deletion(channel: channel.id)) }
        case .removal(let role):
            Confirmation(
                question: String(
                    localized: "Remove \(role.shownName) from \(channel.shownName)?"),
                detail: channel.access.count == 1
                    ? String(localized: "The channel opens to everyone again.")
                    : String(localized: "Who has no other role on the list can’t get in any more."),
                action: "Remove"
            ) { save(.roleRemoval(role.id, channel: channel.id)) }
        }
    }

    // MARK: - Rows

    private var topicLine: String {
        guard let topic = channel.topic, !topic.isEmpty else {
            return String(localized: "No topic")
        }
        return topic
    }

    private func row(
        _ part: ChannelChange.Part, _ name: String, line: String, identifier: String,
        act: @escaping () -> Void
    ) -> some View {
        ChangeRow(part: part, saving: saving, account: account) {
            Button(action: act) {
                ChangeRowLabel(
                    name: name, line: line, icon: "edit", isChanging: channels.isChanging(part))
            }
            .buttonStyle(.plain)
            // Around the whole row it would take the place of what the line of a failure is called.
            .accessibilityIdentifier(identifier)
        }
        .disabled(channels.isChanging(part))
        .settingsRow()
    }

    @ViewBuilder private var category: some View {
        let rows = channels.channels.listed
        let categories = rows.map(\.channel).filter { $0.kind == .category }
        let part = ChannelChange.Part.place(channel: channel.id)
        if !categories.isEmpty {
            ChangeRow(part: part, saving: saving, account: account) {
                AwaitedControl(isChanging: channels.isChanging(part)) {
                    Picker(selection: choice(in: rows)) {
                        CategoryChoices(categories: categories)
                    } label: {
                        SettingsLabel(String(localized: "Category"))
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("channel-category")
                }
            }
            .settingsRow()
        }
    }

    private func choice(in rows: [ListedChannel]) -> Binding<String?> {
        Binding {
            rows.first { $0.id == channel.id }?.category?.id
        } set: { chosen in
            if let move = rows.move(channel.id, into: chosen) { save(.place(move)) }
        }
    }

    private var deletion: some View {
        let part = ChannelChange.Part.deletion(channel: channel.id)
        return ChangeRow(part: part, saving: saving, account: account) {
            DangerRow(
                name: isCategory
                    ? String(localized: "Delete category") : String(localized: "Delete channel"),
                isChanging: channels.isChanging(part)
            ) { panel = .deletion }
            .accessibilityIdentifier("delete-channel")
        }
        .settingsRow()
    }
}
