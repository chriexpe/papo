//! One message and what can be done with it: holding it, or its ⋯, opens Apple's own menu.

import SwiftUI

struct MessageRow: View {
    let message: Message
    /// Shown in a panel only to look at: without its actions and reactions.
    var isCopy = false
    let openProfile: () -> Void
    let delete: () -> Void

    @State private var width: CGFloat = 0

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if message.starts {
                Button(action: openProfile) { Picture(message.author, size: 44) }
                    .buttonStyle(.plain)
                    .accessibilityHidden(true)
            } else {
                Color.clear.frame(width: 44, height: 1)
            }
            VStack(alignment: .leading, spacing: 4) {
                if message.starts { heading }
                if let quote = message.quote { Quote(text: quote) }
                if message.picture { picture } else { text }
                if !message.reactions.isEmpty, !isCopy { reactions }
                if message.failed {
                    Menu("Not sent · tap to retry or discard") { menu }
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, message.mentionsYou ? 6 : 1)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            self.width = width
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card, in: shape)
        .contentShape(shape)
        .contentShape(.contextMenuPreview, HeldMessage(width: width))
        .contextMenu { menu.tint(.primary) }
        .padding(.horizontal, 4)
        .padding(.top, message.starts ? 14 : 0)
    }

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    /// In the chat a message has the chat's own colour, which shows once it is held and lifts.
    private var card: Color {
        if message.mentionsYou { .papoMention } else { isCopy ? .clear : .papoContent }
    }

    private var menu: some View { MessageMenu(message: message, delete: delete) }

    private var heading: some View {
        HStack(spacing: 8) {
            Button(action: openProfile) { Text(message.author.name).fontWeight(.semibold) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the profile")
            Text(message.time).font(.caption).foregroundStyle(Color.papoMuted)
            if !isCopy {
                Menu {
                    menu
                } label: {
                    Image("more")
                        .foregroundStyle(Color.papoMuted)
                        .contentShape(.rect.inset(by: -12))
                }
                .accessibilityLabel("Message actions")
            }
        }
    }

    private var text: some View {
        Text(
            message.mentionsYou
                ? "\(Text("@Rowan").bold().foregroundStyle(.tint)) \(message.text)"
                : "\(message.text)")
    }

    private var picture: some View {
        LinearGradient(colors: [.yellow, .orange, .blue], startPoint: .top, endPoint: .bottom)
            .frame(width: 300, height: 200)
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
    }

    private var reactions: some View {
        HStack(spacing: 6) {
            ForEach(message.reactions) { reaction in
                HStack(spacing: 6) {
                    Text(reaction.emoji).font(.title3)
                    Text("\(reaction.count)").font(.subheadline)
                }
                .foregroundStyle(
                    reaction.isYours ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
                )
                .padding(.horizontal, 10)
                .frame(minHeight: 34)
                .background(
                    reaction.isYours ? Color.papoSelected : .papoTile,
                    in: .rect(cornerRadius: 16, style: .continuous))
            }
        }
    }
}

/// The part of a row that lifts when it is held: the message, without the empty rest of the row. iOS
/// shrinks what is almost as wide as the screen.
private nonisolated struct HeldMessage: Shape {
    let width: CGFloat

    func path(in row: CGRect) -> Path {
        let message = CGRect(
            x: row.minX, y: row.minY, width: min(width, row.width), height: row.height)
        return Path(roundedRect: message, cornerRadius: 18, style: .continuous)
    }
}

private struct Quote: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "arrowshape.turn.up.left").imageScale(.small)
            Text(text).lineLimit(2)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(8)
        .background(Color.papoTile.opacity(0.6), in: .rect(cornerRadius: 8, style: .continuous))
    }
}

/// Reactions are the menu's first row: Apple's menu has no place for them above the message.
private struct MessageMenu: View {
    let message: Message
    let delete: () -> Void

    /// Six places fit in the menu's width, and the last one opens the emoji picker.
    private static let reactions = ["❤️", "👍", "😂", "🎉", "🍋"]

    var body: some View {
        if message.failed {
            Button("Retry", image: "rotate") {}
            Button("Copy text", image: "copy") {}
            Section { Button("Discard", image: "trash", role: .destructive) {} }
        } else {
            ControlGroup {
                ForEach(Self.reactions, id: \.self) { emoji in
                    Button {
                    } label: {
                        Label {
                            Text(emoji)
                        } icon: {
                            Image(emoji: emoji)
                        }
                    }
                }
                Button("More emoji", image: "smile-wink-plus") {}
            }
            .controlGroupStyle(.palette)
            .menuActionDismissBehavior(.enabled)
            Section {
                Button("Reply", image: "reply") {}
                if message.author == .rowan { Button("Edit", image: "edit") {} }
                Button("Pin", image: "pin") {}
                Button("Copy text", image: "copy") {}
            }
            Section {
                Button("Copy as Markdown", image: "markdown") {}
                Button("Copy ID", image: "id") {}
                if !message.reactions.isEmpty { Button("View reactions", image: "smile") {} }
            }
            if message.author == .rowan {
                Section {
                    Button("Delete message", image: "trash", role: .destructive, action: delete)
                }
            }
        }
    }
}

extension Image {
    /// A menu's palette shows only pictures, so the emoji is drawn into one.
    fileprivate init(emoji: String) {
        let attributes = [NSAttributedString.Key.font: UIFont.systemFont(ofSize: 24)]
        let emoji = emoji as NSString
        let size = emoji.size(withAttributes: attributes)
        let picture = UIGraphicsImageRenderer(size: size).image { _ in
            emoji.draw(at: .zero, withAttributes: attributes)
        }
        self.init(uiImage: picture.withRenderingMode(.alwaysOriginal))
    }
}
