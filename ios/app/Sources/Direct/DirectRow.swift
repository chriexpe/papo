//! One direct conversation in Direct's list: who it is with, and what was not read yet. A tap opens
//! it, and one on the picture the person's profile.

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
        .accessibilityActions {
            if let account { Button("View profile") { showProfile(account) } }
        }
        .overlay(alignment: .leading) {
            if let account {
                // As high as the row, and as far as the name.
                Color.clear
                    .frame(width: 62)
                    .leading(to: conversation.userId) { _ in showProfile(account) }
            }
        }
    }

    private func showProfile(_ account: OpenAccount) {
        openPerson(PeopleShown(account: account, person: conversation.userId))
    }

    /// Whose conversation it is needs saying only when there is another server.
    private var server: String? {
        let servers = model.accounts.servers
        guard servers.count > 1 else { return nil }
        return servers.first { $0.id == conversation.account.serverId }
            .map { model.face(of: $0).name }
    }
}

extension FfiDirectMessageItem {
    /// Also tells it apart from one of another server, which may have the same ID.
    var place: Page { .conversation(account: account, channelId: channelId) }
    var shownName: String { name ?? String(localized: "Someone") }
}
