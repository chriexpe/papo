//! One direct conversation in Direct's list: who it is with, and what was not read yet. A tap opens
//! it, and one on the picture the person's profile. Holding it offers what can be done about them.

import PapoFFI
import PapoModel
import SwiftUI

struct DirectRow: View {
    let conversation: FfiDirectMessageItem
    let openPerson: (PeopleShown) -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        let account = model.open[conversation.account]
        let badge = model.open.badge(of: conversation)
        let colour = account?.people[conversation.userId]?.nameColour
        NavigationLink(value: conversation.place) {
            Row(
                name: conversation.shownName, line: server ?? "", unread: badge.hasUnread,
                colour: colour.map(Color.init(chosen:)) ?? .primary
            ) {
                Tile(
                    name: conversation.shownName, size: 44,
                    picture: .userAvatar(user: conversation.userId), account: account)
            } mark: {
                UnreadMark(badge: badge, counts: .messages)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("direct-row")
        .accessibilityActions { offers(account) }
        .overlay(alignment: .leading) {
            if let account {
                // As high as the row, and as far as the name.
                Color.clear
                    .frame(width: 62)
                    .leading(to: conversation.userId) { _ in showProfile(account) }
            }
        }
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 14, style: .continuous))
        .contextMenu { offers(account) }
    }

    /// Whoever is blocked leaves the list at once, so nobody is unblocked here.
    @ViewBuilder private func offers(_ account: OpenAccount?) -> some View {
        if let account {
            Button {
                showProfile(account)
            } label: {
                Label("Profile", image: "user")
            }
            Button {
                model.close(conversation)
            } label: {
                Label("Close conversation", image: "x")
            }
            Button(role: .destructive) {
                model.perform(.block, on: conversation.userId, by: account)
            } label: {
                Label("Block", image: "block")
            }
        }
    }

    private func showProfile(_ account: OpenAccount) {
        openPerson(PeopleShown(account: account, person: conversation.userId))
    }

    /// Whose conversation it is needs saying only when there is another server.
    private var server: String? {
        model.hasSeveralServers ? model.serverName(of: conversation.account) : nil
    }
}

extension FfiDirectMessageItem {
    /// Also tells it apart from one of another server, which may have the same ID.
    var place: Page { .conversation(account: account, channelId: channelId) }
    var shownName: String { name ?? String(localized: "Someone") }
}
