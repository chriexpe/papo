//! Channels and people that a search found by their name, in sections that leave room for what comes
//! after them.

import PapoFFI
import PapoModel
import SwiftUI

/// Nothing when nothing was found.
struct NameSection<Item: Hashable, Content: View>: View {
    let name: String
    let items: [Item]
    /// What the items were found by.
    let typed: String
    @ViewBuilder let row: (Item) -> Content

    /// For which text the person asked for the rest. Another one begins with the first few again.
    @State private var wholeFor: String?

    /// How many show at first. The messages are under them.
    private let few = 5

    var body: some View {
        if !items.isEmpty {
            let isCut = items.count > few && wholeFor != typed
            SectionName(name)
            ForEach(isCut ? Array(items.prefix(few)) : items, id: \.self, content: row)
            if isCut {
                LinkButton(name: "Show more") { wholeFor = typed }
                    .padding(.horizontal, 12)
                    .accessibilityLabel(Text("Show more, \(name)"))
                    .accessibilityIdentifier("search-more")
            }
        }
    }
}

struct FoundChannelRow: View {
    let channel: FfiChannelItem
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Row(
                name: channel.name ?? String(localized: "Unnamed"), line: channel.topic ?? ""
            ) {
                ChannelIcon(kind: channel.kind)
            } mark: {
                EmptyView()
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("found-channel")
    }
}

struct FoundPersonRow: View {
    let person: FoundNames.Person
    let open: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        let account = model.open[person.account]
        let colour = account?.people[person.userId]?.nameColour
        Button(action: open) {
            Row(
                name: person.name, line: model.handle(of: person.username, on: person.account),
                colour: colour.map(Color.init(chosen:)) ?? .primary
            ) {
                Tile(
                    name: person.name, size: 40, picture: .userAvatar(user: person.userId),
                    account: account)
            } mark: {
                EmptyView()
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(
            person.channelId == nil ? "Opens the profile" : "Opens the conversation"
        )
        .accessibilityIdentifier("found-person")
    }
}
