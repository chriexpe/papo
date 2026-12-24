//! Chats: one server's channels, its voice channel, and the way into a conversation.

import SwiftUI

struct ChatsScreen: View {
    @State private var query = ""

    var body: some View {
        PlaceScreen {
            ServerTitle()
        } content: {
            SearchField(prompt: "Search channels, people, messages", text: $query)
                .padding(.horizontal, 4)
            ForEach(Channel.groups, id: \.name) { group in
                SectionName(group.name.uppercased())
                ForEach(group.channels) { channel in
                    NavigationLink(value: Page.conversation(channel)) { row(channel) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            // Its icons as in the menus that a tap opens.
                            ChannelMenu(channel: channel).tint(.primary)
                        }
                }
            }
            voice
        }
    }

    private func row(_ channel: Channel) -> some View {
        Row(name: channel.name, line: channel.topic, unread: channel.unread) {
            IconTile("hash", colour: .papoMuted)
        } mark: {
            UnreadMark(mentions: channel.mentions, unread: channel.unread)
        }
    }

    @ViewBuilder private var voice: some View {
        SectionName("VOICE")
        Row(name: "Prep table", line: "You are here") {
            IconTile("speaker", colour: .papoSpeaking)
        } mark: {
            Text("3").font(.footnote).foregroundStyle(Color.papoMuted)
        }
        .background(Color.papoSelected, in: .rect(cornerRadius: 18, style: .continuous))
        ForEach([Person.rowan, .priya, .tomas]) { person in
            HStack(spacing: 12) {
                Picture(person, size: 22, talking: person == .priya)
                Text(person == .rowan ? "You" : person.name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 60)
            .frame(minHeight: 44)
        }
    }
}

/// Holding a channel.
private struct ChannelMenu: View {
    let channel: Channel

    @Environment(LookModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if channel.unread { Button("Mark as read", image: "check") {} }
        Picker(selection: $model.notifications) {
            ForEach(Notifications.allCases, id: \.self) { Text($0.rawValue) }
        } label: {
            Label("Notifications", image: "bell")
        }
        .pickerStyle(.menu)
        Menu {
            ForEach(["15 minutes", "1 hour", "8 hours", "24 hours", "Always"], id: \.self) { time in
                Button(time) {}
            }
        } label: {
            Label("Mute for", image: "bell-off")
        }
    }
}

private struct IconTile: View {
    let icon: String
    let colour: Color

    init(_ icon: String, colour: Color) {
        self.icon = icon
        self.colour = colour
    }

    var body: some View {
        Image(decorative: icon)
            .foregroundStyle(colour)
            .frame(width: 44, height: 44)
            .background(Color.papoTile, in: .rect(cornerRadius: 14, style: .continuous))
    }
}
