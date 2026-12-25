//! What people reacted with under a message, and how many did. A tap on one joins in or takes the own
//! reaction back, and a hold shows who reacted.

import PapoFFI
import PapoModel
import SwiftUI

struct ReactionChips: View {
    let row: MessageRow
    let account: OpenAccount
    let actions: ReactionActions

    var body: some View {
        FlowLayout(spacing: ReactionChip.gap) {
            ForEach(row.reactions, id: \.emoji) { reaction in
                ReactionChip(reaction: reaction, row: row, account: account, actions: actions)
            }
        }
    }
}

private struct ReactionChip: View {
    static let gap: CGFloat = 6

    let reaction: MessageRow.Reaction
    let row: MessageRow
    let account: OpenAccount
    let actions: ReactionActions

    @State private var isPressed = false

    var body: some View {
        ReactionLabel(reaction: reaction, isMarked: reaction.isOwn, account: account)
            .opacity(isPressed || isWaiting ? 0.5 : 1)
            .accessibilityHidden(true)
            .overlay {
                ReactionControl(
                    name: reaction.spoken(for: account), hint: hint, isOwn: reaction.isOwn,
                    tap: { actions.toggle(reaction.emoji, row) },
                    hold: { actions.view(row, reaction.emoji) },
                    press: { isPressed = $0 }
                )
                // A little larger than it looks, up to the ones beside it.
                .padding(-Self.gap / 2)
            }
    }

    /// The count stays the server's until it has the change.
    private var isWaiting: Bool { account.ownReactions.isWaiting(reaction.emoji, on: row.id) }

    /// Nil where a tap does nothing.
    private var hint: String? {
        actions.mayToggle(reaction)
            ? reaction.emoji.nameOfToggling(isOwn: reaction.isOwn, for: account) : nil
    }
}

/// An emoji and how many reacted with it.
struct ReactionLabel: View {
    let reaction: MessageRow.Reaction
    let isMarked: Bool
    let account: OpenAccount

    @ScaledMetric(relativeTo: .title3) private var pictureSide: CGFloat = 22

    var body: some View {
        HStack(spacing: 6) {
            emoji
            Text(reaction.count, format: .number)
                .font(.subheadline.weight(isMarked ? .semibold : .regular))
                .monospacedDigit()
        }
        .foregroundStyle(isMarked ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .padding(.horizontal, 10)
        .frame(minHeight: 34)
        .background(
            isMarked ? Color.papoSelected : .papoTile,
            in: .rect(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private var emoji: some View {
        switch reaction.emoji {
        case .unicode(let glyph): Text(verbatim: glyph).font(.title3)
        case .custom(let id): EmojiPicture(emojiId: id, side: pictureSide, account: account)
        }
    }
}

extension MessageRow.Reaction {
    /// The emoji, how many reacted with it, and whether the account did.
    func spoken(for account: OpenAccount) -> String {
        let name = emoji.name(for: account)
        return isOwn
            ? String(localized: "\(name), \(count), including you") : "\(name), \(count)"
    }
}

extension FfiReactionEmoji {
    /// VoiceOver knows the names of those that every device has.
    func name(for account: OpenAccount) -> String {
        switch self {
        case .unicode(let glyph): glyph
        case .custom(let id): account.emojis[id]?.name ?? String(localized: "Emoji")
        }
    }

    /// What reacting with it is called, or taking an own reaction back.
    func nameOfToggling(isOwn: Bool, for account: OpenAccount) -> String {
        let name = name(for: account)
        return isOwn
            ? String(localized: "Remove your \(name) reaction")
            : String(localized: "React with \(name)")
    }
}

/// One of the server's emoji by itself. Its square is there before the picture.
private struct EmojiPicture: View {
    let emojiId: String
    let side: CGFloat
    let account: OpenAccount

    @Environment(\.displayScale) private var scale

    var body: some View {
        let request = account.emojiRequest(emojiId, maxPixels: Int(side * scale))
        LoadedPicture(requests: request.map { [$0] } ?? [], account: account) { phase in
            if case .shown(let image) = phase {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.papoMuted.opacity(0.25).clipShape(.rect(cornerRadius: 5, style: .continuous))
            }
        }
        .frame(width: side, height: side)
    }
}

/// Side by side from the leading edge, and on to the next line where there is no more room.
private nonisolated struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        lines(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (subview, corner) in zip(subviews, lines(bounds.width, subviews).corners) {
            subview.place(
                at: CGPoint(x: bounds.minX + corner.x, y: bounds.minY + corner.y),
                proposal: .unspecified)
        }
    }

    private func lines(
        _ width: CGFloat, _ subviews: Subviews
    ) -> (corners: [CGPoint], size: CGSize) {
        var corners: [CGPoint] = []
        var size = CGSize.zero
        var next = CGPoint.zero
        for subview in subviews {
            let chip = subview.sizeThatFits(.unspecified)
            // Half a point of slack, since the width comes back rounded to the screen's pixels.
            if next.x > 0, next.x + chip.width > width + 0.5 {
                next = CGPoint(x: 0, y: size.height + spacing)
            }
            corners.append(next)
            size.width = max(size.width, next.x + chip.width)
            size.height = max(size.height, next.y + chip.height)
            next.x += chip.width + spacing
        }
        return (corners, size)
    }
}
