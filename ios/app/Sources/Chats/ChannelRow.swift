//! A channel in Chats. A tap opens it: a text channel at its messages, and a voice channel at its call,
//! which nobody joins by that. A swipe and holding it offer the same: marking it as read, and muting it.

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
            name: channel.name ?? String(localized: "Unnamed"), line: line,
            unread: hasUnread && !isMuted, colour: .primary.opacity(isMuted ? 0.55 : 1)
        ) {
            ChannelIcon(kind: channel.kind, isHere: isHere)
        } mark: {
            if isMuted {
                Image(decorative: "bell-off")
                    .resizable()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Color.papoMuted)
                    .spoken(as: "Muted")
            } else if channel.badge.count == nil, peopleInCall > 0 {
                Text(peopleInCall, format: .number)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityLabel("\(peopleInCall) in the call")
            } else {
                UnreadMark(badge: channel.badge)
            }
        }
        .background(
            isHere ? Color.papoSelected : .clear, in: .rect(cornerRadius: 14, style: .continuous))
    }

    private var place: CallPlace { CallPlace(account: account.id, channelId: channel.id) }

    /// Whether the person is in its call.
    private var isHere: Bool { model.call.place == place }

    private var peopleInCall: Int {
        guard channel.kind == .voice else { return 0 }
        return model.call.people(in: place, of: account.rooms)?.people.count ?? 0
    }

    private var line: String {
        if isHere { return String(localized: "You are here") }
        if let topic = channel.topic, !topic.isEmpty { return topic }
        // Without a connection nobody knows.
        let isKnown = account.rooms.access(to: channel.id) != .unknown
        guard channel.kind == .voice, isKnown, peopleInCall == 0 else { return "" }
        return String(localized: "Nobody’s in the call")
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
    /// Whether the person is in its call.
    var isHere = false

    var body: some View {
        if kind == .voice {
            tile(Image(decorative: "speaker")).spoken(as: "Voice channel")
        } else {
            tile(Image(decorative: "hash"))
        }
    }

    private func tile(_ image: Image) -> some View {
        image
            .foregroundStyle(isHere ? Color.papoAvailable : .papoMuted)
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
