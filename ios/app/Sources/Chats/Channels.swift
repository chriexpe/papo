//! One account's channels under their categories. Voice channels are left out while the app has no
//! calls, although they hold messages too.

import PapoFFI
import PapoModel
import SwiftUI

struct Channels: View {
    let account: OpenAccount

    var body: some View {
        let sections = account.channels.channels.filter { $0.kind != .voice }.sections
        if let trouble = account.facts.connection.trouble {
            // Every start connects first.
            WhenSlow { ConnectionBanner(trouble: trouble) { try? account.session.reconnect() } }
        }
        if !account.channels.isLoaded, sections.isEmpty {
            WhenSlow { ProgressView().frame(maxWidth: .infinity).padding(.top, 48) }
        } else if sections.isEmpty {
            Notice(
                "A little quiet here.", detail: "Your text channels will appear here.",
                icon: "chat"
            )
            .padding(.top, 48)
        }
        ForEach(sections) { section in
            if let name = section.name {
                SectionName(name.uppercased()).accessibilityLabel(Text(verbatim: name))
            }
            ForEach(section.channels, id: \.id) { channel in
                ChannelRow(account: account.id, channel: channel)
            }
        }
    }
}

private struct ChannelRow: View {
    let account: FfiAccountId
    let channel: FfiChannelItem

    var body: some View {
        let badge = channel.badge
        NavigationLink(value: Page.conversation(account: account, channelId: channel.id)) {
            Row(
                name: channel.name ?? String(localized: "Unnamed"), line: channel.topic ?? "",
                unread: badge.hasUnread
            ) {
                Image(decorative: "hash")
                    .foregroundStyle(Color.papoMuted)
                    .frame(width: 44, height: 44)
                    .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
            } mark: {
                UnreadMark(badge: badge)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("channel-row")
    }
}
