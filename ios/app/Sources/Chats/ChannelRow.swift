//! A channel in Chats. A tap opens it at its messages, also a voice channel, which is a channel like
//! any other with a call besides. A swipe and holding it offer the same: marking it as read, and
//! muting it.

import PapoFFI
import PapoModel
import SwiftUI

struct ChannelRow: View {
    let account: OpenAccount
    let channel: FfiChannelItem

    @Environment(AppModel.self) private var model
    /// Asks for how long to mute, where no menu can: after a swipe, and for VoiceOver.
    @State private var asksForLength = false

    private var isMuted: Bool { account.mutes[channel.id] != nil }
    private var hasUnread: Bool { channel.badge.hasUnread }

    var body: some View {
        Button {
            model.navigation.open(.conversation(account: account.id, channelId: channel.id))
        } label: {
            content
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("channel-row")
        .accessibilityActions { spokenActions }
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 14, style: .continuous))
        .contextMenu { ChannelMenu(account: account, channel: channel, model: model) }
        .swipeActions(edge: .leading) {
            if hasUnread {
                Button(action: markAsRead) { Label("Read", image: "check") }
                    .tint(.papoSwipedRead)
            }
        }
        // Not with a long swipe: muting asks for how long, and unmuting would happen by accident.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if isMuted {
                Button(action: unmute) { Label("Unmute", image: "bell") }.tint(.papoSwipedMute)
            } else {
                Button(action: askForLength) { Label("Mute", image: "bell-off") }
                    .tint(.papoSwipedMute)
            }
        }
        .confirmationDialog("Mute for", isPresented: $asksForLength, titleVisibility: .visible) {
            MuteLengthButtons { model.mute(channel, of: account.id, for: $0) }
        }
    }

    private var content: some View {
        Row(
            name: channel.name ?? String(localized: "Unnamed"), line: channel.topic ?? "",
            unread: hasUnread && !isMuted, colour: .primary.opacity(isMuted ? 0.55 : 1)
        ) {
            ChannelIcon(kind: channel.kind)
        } mark: {
            if isMuted {
                Image(decorative: "bell-off")
                    .resizable()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Color.papoMuted)
                    .spoken(as: "Muted")
            } else {
                UnreadMark(badge: channel.badge)
            }
        }
    }

    @ViewBuilder private var spokenActions: some View {
        if hasUnread {
            Button("Mark as read", action: markAsRead)
        }
        if isMuted {
            Button("Unmute channel", action: unmute)
        } else {
            Button("Mute channel", action: askForLength)
        }
    }

    private func askForLength() { asksForLength = true }

    private func markAsRead() { model.markRead(channel, of: account.id) }

    private func unmute() { model.unmute(channel, of: account.id) }
}

struct ChannelIcon: View {
    let kind: FfiChannelKind

    var body: some View {
        if kind == .voice {
            tile(Image(decorative: "speaker")).spoken(as: "Voice channel")
        } else {
            tile(Image(decorative: "hash"))
        }
    }

    private func tile(_ image: Image) -> some View {
        image
            .foregroundStyle(Color.papoMuted)
            .frame(width: 44, height: 44)
            .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
    }
}

extension View {
    /// Makes a picture count for the name of the button that it is in. SwiftUI makes that of the words
    /// inside, and leaves out what a picture is called.
    fileprivate func spoken(as words: LocalizedStringKey) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(Text(words))
    }
}
