//! One notification in Activity's list: who wrote what, where and when. A tap opens its conversation
//! at the message; holding a new one marks it as read without opening it.

import PapoFFI
import PapoModel
import SwiftUI

struct ActivityRow: View {
    let row: InboxRow

    @Environment(AppModel.self) private var model

    private let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        let place = model.activity.place(of: row)
        Button {
            model.openConversation(of: row)
        } label: {
            NotificationFace(row: row, place: caption(place))
                .background(row.isRead ? Color.clear : .papoSelected, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(place == .gone)
        .accessibilityIdentifier("activity-row")
        .contentShape(.contextMenuPreview, shape)
        .contextMenu { markAsRead }
        .accessibilityActions { markAsRead }
        .padding(.bottom, 2)
    }

    @ViewBuilder private var markAsRead: some View {
        if !row.isRead {
            Button {
                model.markRead(row)
            } label: {
                Label("Mark notification as read", image: "check")
            }
        }
    }

    /// Whose server it is needs saying only when there is another one.
    private func caption(_ place: ActivityPlace) -> String {
        let server = model.hasSeveralServers ? model.serverName(of: row.account) : nil
        return [words(for: place), server].compactMap(\.self).joined(separator: " · ")
    }

    private func words(for place: ActivityPlace) -> String? {
        switch place {
        case .channel(let name):
            let name = name ?? String(localized: "Unnamed")
            return String(localized: "in #\(name)")
        case .direct: return String(localized: "direct message")
        case .gone: return String(localized: "Conversation unavailable")
        case .unknown: return nil
        }
    }
}

private struct NotificationFace: View {
    let row: InboxRow
    let place: String

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Very large text leaves no room for the words and a time beside each other.
        let layout =
            textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
        let account = model.open[row.account]
        let author = account?.people.author(row.author, avatar: row.avatar)
        let name = author?.shownName ?? String(localized: "Someone")
        HStack(alignment: .top, spacing: 12) {
            picture(of: author, named: name, account)
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .fontWeight(.semibold)
                        .foregroundStyle(author?.colour.map(Color.init(chosen:)) ?? .primary)
                        .lineLimit(1)
                    if !place.isEmpty {
                        Text(verbatim: place)
                            .font(.footnote)
                            .foregroundStyle(Color.papoMuted)
                            .lineLimit(1)
                    }
                    Text(verbatim: words(account?.people))
                        .font(.subheadline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 8) {
                    Text(row.madeAt, format: .messageTime)
                        .font(.footnote)
                        .foregroundStyle(Color.papoMuted)
                        .fixedSize()
                    if !row.isRead {
                        Circle().fill(.tint).frame(width: 8, height: 8).accessibilityLabel("Unread")
                    }
                }
            }
        }
        .padding(8)
    }

    /// Nobody's initials would be wrong for an author whom the notification does not name.
    @ViewBuilder private func picture(
        of author: MessageAuthor?, named name: String, _ account: OpenAccount?
    ) -> some View {
        if row.author == .unavailable {
            Image(decorative: "bell")
                .foregroundStyle(Color.papoMuted)
                .frame(width: 40, height: 40)
                .background(Color.papoTile, in: .rect(cornerRadius: 13, style: .continuous))
        } else {
            Tile(name: name, size: 40, picture: author?.picture, account: account)
        }
    }

    private func words(_ people: People?) -> String {
        let nobody = String(localized: "@unknown")
        let names =
            people?.names(of: row.mentioned, nobody: nobody)
            ?? MentionNames(names: [:], nobody: nobody)
        return row.words(names, spoiler: "▮▮▮") ?? String(localized: "New message")
    }
}
