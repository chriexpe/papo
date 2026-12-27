//! The channels and categories of a server in their order, and the way to a new one. Holding one lifts it, to
//! move it to another place, also into another category.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerChannelsPage: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var saving = ChangeSaving<ChannelChange>()
    @State private var panel: Panel?

    private enum Panel: Identifiable {
        case channel, category

        var id: Self { self }
    }

    private var channels: ChannelManagement { account.channelManagement }

    var body: some View {
        SettingsPage(name: ManagingPage.channels.name) {
            Section {
                creation(.newChannel, String(localized: "Create channel")) { panel = .channel }
                    .accessibilityIdentifier("create-channel")
                creation(.newCategory, String(localized: "Create category")) { panel = .category }
                    .accessibilityIdentifier("create-category")
            }
            list
        }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .sheet(item: $panel) { panel in view(panel) }
    }

    private func save(_ change: ChannelChange) { saving.save(change, of: account, in: model) }

    // MARK: - Something new

    private func creation(
        _ part: ChannelChange.Part, _ name: String, act: @escaping () -> Void
    ) -> some View {
        ChangeRow(part: part, saving: saving, account: account) {
            Button(action: act) {
                ChangeRowLabel(
                    name: name, line: nil, icon: "plus", isChanging: channels.isChanging(part))
            }
            .buttonStyle(.plain)
        }
        .disabled(!account.channels.isLoaded || channels.isChanging(part))
        .settingsRow()
    }

    @ViewBuilder private func view(_ panel: Panel) -> some View {
        let names = channels.channels.compactMap(\.name)
        switch panel {
        case .channel:
            NewChannelPanel(
                categories: channels.channels.filter { $0.kind == .category }, others: names
            ) { save(.creation($0)) }
        case .category:
            ChannelNamePanel(kind: .category, others: names) {
                save(.creation(NewChannel(name: $0, kind: .category)))
            }
        }
    }

    // MARK: - The order

    @ViewBuilder private var list: some View {
        let rows = channels.channels.listed
        Section {
            if !account.channels.isLoaded {
                ProgressView()
                    .accessibilityLabel("Loading")
                    .frame(maxWidth: .infinity)
                    .settingsRow()
            }
            ForEach(rows) { row in
                ManagedChannelRow(row: row, saving: saving, account: account) { step in
                    guard let move = rows.move(row.id, step) else { return }
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { carryOut(move) }
                } steps: {
                    ListStep.allCases.filter { rows.move(row.id, $0) != nil }
                }
                .moveDisabled(rows.count == 1)
            }
            .onMove { places, destination in
                guard let place = places.first,
                    let move = rows.move(from: place, to: destination)
                else { return }
                carryOut(move)
            }
        } footer: {
            if account.channels.isLoaded {
                Text(
                    rows.isEmpty
                        ? "No channels yet." : "Hold a channel or category and drag it to move it.")
            }
        }
    }

    /// VoiceOver says which place it has then.
    private func carryOut(_ move: ChannelMove) {
        save(.place(move))
        let rows = channels.channels.listed
        guard let moved = rows.first(where: { $0.id == move.channelId }) else { return }
        let siblings = rows.filter { $0.category?.id == moved.category?.id }
        guard let place = siblings.firstIndex(where: { $0.id == moved.id }) else { return }
        let words = String(localized: "\(place + 1) of \(siblings.count)")
        speak([moved.category?.name, words].compactMap(\.self).joined(separator: ", "))
    }
}

private struct ManagedChannelRow: View {
    let row: ListedChannel
    let saving: ChangeSaving<ChannelChange>
    let account: OpenAccount
    let move: (ListStep) -> Void
    let steps: () -> [ListStep]

    private var part: ChannelChange.Part { .place(channel: row.id) }

    var body: some View {
        NavigationLink(value: Page.managedChannel(row.id, account: account.id)) {
            ChangeRow(part: part, saving: saving, account: account) {
                HStack(spacing: 12) {
                    SettingsLabel(row.channel.shownName, line: row.channel.kind.name, icon: icon)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if account.channelManagement.isChanging(part) {
                        ProgressView().accessibilityLabel("Saving…")
                    }
                }
            }
        }
        .padding(.leading, row.category == nil ? 0 : 24)
        .settingsRow()
        .accessibilityIdentifier("managed-channel")
        .accessibilityHint(row.category.map { Text("In \($0.shownName)") } ?? Text(verbatim: ""))
        .accessibilityActions {
            ForEach(steps(), id: \.self) { step in
                Button(step.name) { move(step) }
            }
        }
    }

    private var icon: String {
        switch row.channel.kind {
        case .text: "hash"
        case .voice: "speaker"
        case .category: "stack"
        }
    }
}
