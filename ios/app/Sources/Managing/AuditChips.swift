//! What narrows the audit log, as a row of chips: one that is on or off, menus with the choices of the
//! others, and taking all of it away.

import PapoFFI
import PapoModel
import SwiftUI

struct AuditChips: View {
    let log: AuditLog
    let account: OpenAccount

    var body: some View {
        @Bindable var log = log
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                deleted
                type($log.filter.family)
                channel($log.filter.channel)
                date($log.filter.period)
                order($log.filter.oldestFirst)
                if log.isNarrowed { clear }
            }
        }
        .scrollIndicators(.hidden)
        .frame(minHeight: 44)
        // Its height is that of the words, not what the list leaves.
        .fixedSize(horizontal: false, vertical: true)
    }

    private var deleted: some View {
        Button {
            log.filter.deleted.toggle()
        } label: {
            AuditChip(name: String(localized: "Deleted messages"), isSet: log.filter.deleted)
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(log.filter.deleted ? .isSelected : [])
        .accessibilityIdentifier("audit-deleted")
    }

    private func type(_ family: Binding<FfiAuditFamily?>) -> some View {
        menu(
            String(localized: "Type"), shown: log.filter.family?.name, identifier: "audit-type",
            selection: family
        ) {
            Text("All").tag(nil as FfiAuditFamily?)
            ForEach(auditFamilies(), id: \.self) { family in
                Text(verbatim: family.name).tag(family as FfiAuditFamily?)
            }
        }
    }

    private func channel(_ channel: Binding<String?>) -> some View {
        let chosen = log.filter.channel.map {
            // It may have been deleted since.
            account.channelName(ofId: $0) ?? String(localized: "Channel")
        }
        return menu(
            String(localized: "Channel"), shown: chosen, identifier: "audit-channel",
            selection: channel
        ) {
            Text("All channels").tag(nil as String?)
            ForEach(account.messageChannels, id: \.id) { channel in
                Text(verbatim: channel.markedName).tag(channel.id as String?)
            }
        }
    }

    private func date(_ period: Binding<FfiAuditPeriod>) -> some View {
        menu(
            String(localized: "Date"),
            shown: log.filter.period == .any ? nil : log.filter.period.name,
            identifier: "audit-date", selection: period
        ) {
            ForEach(auditPeriods(), id: \.self) { period in
                Text(verbatim: period.name).tag(period)
            }
        }
    }

    private func order(_ oldestFirst: Binding<Bool>) -> some View {
        menu(
            String(localized: "Order"),
            shown: log.filter.oldestFirst ? String(localized: "Oldest first") : nil,
            identifier: "audit-order", selection: oldestFirst
        ) {
            Text("Newest first").tag(false)
            Text("Oldest first").tag(true)
        }
    }

    private var clear: some View {
        Button {
            log.clearFilters()
        } label: {
            Text("Clear filters")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.papoLink)
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("audit-clear")
    }

    /// `shown` is what was chosen, in place of the name. Nil for what is so without a choice.
    private func menu<Value: Hashable>(
        _ name: String, shown: String?, identifier: String, selection: Binding<Value>,
        @ViewBuilder choices: () -> some View
    ) -> some View {
        Menu {
            Picker(selection: selection, content: choices) { Text(verbatim: name) }
        } label: {
            AuditChip(name: shown ?? name, isSet: shown != nil, opensMenu: true)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: shown ?? ""))
        .accessibilityIdentifier(identifier)
    }
}

private struct AuditChip: View {
    let name: String
    let isSet: Bool
    var opensMenu = false

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: name).font(.subheadline.weight(.medium)).lineLimit(1)
            if opensMenu {
                Image(decorative: "chevron-down").resizable().frame(width: 14, height: 14)
            }
        }
        .foregroundStyle(isSet ? Color.papoLink : .primary)
        .padding(.horizontal, 12)
        .frame(minHeight: 34)
        .background(isSet ? Color.papoSelected : .papoTile, in: .capsule)
        // As high as a finger needs.
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
