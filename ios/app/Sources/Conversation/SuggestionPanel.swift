//! What is offered over the field while an @ or a : is typed, on glass that grows out of the composer. A
//! tap puts it into the text, and the keyboard stays. What fits is `Suggestions`' to say.

import PapoFFI
import PapoModel
import SwiftUI

struct SuggestionPanel: View {
    let suggestions: Suggestions
    let composer: Composer
    let account: OpenAccount
    /// Whether the field is there and has the focus.
    let isWriting: Bool

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// What was offered last, to be seen while the panel goes.
    @State private var latest: [Suggestion] = []
    @State private var position = ScrollPosition(edge: .top)
    @ScaledMetric(relativeTo: .body) private var scaledRowHeight: CGFloat = Self.leastRowHeight

    private static let leastRowHeight: CGFloat = 56
    private static let mostHeight: CGFloat = 216
    private static let margin: CGFloat = 4

    var body: some View {
        let offered = suggestions.offered
        let isOpen = !offered.isEmpty
        list(isOpen ? offered : latest)
            // Lower where a high composer leaves less room.
            .frame(maxHeight: height(for: offered.count))
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
            .contentShape(shape)
            .opacity(isOpen ? 1 : 0)
            .animation(reducesMotion ? nil : .smooth(duration: 0.25), value: offered.count)
            .allowsHitTesting(isOpen)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Suggestions")
            .accessibilityHidden(true, isEnabled: !isOpen)
            .padding(.horizontal, 12)
            // The composer leaves the rest of the gap.
            .padding(.bottom, 2)
            .onChange(of: composer.text, initial: true) { update() }
            .onChange(of: isWriting) { update() }
            .onChange(of: offered) {
                guard isOpen else { return }
                latest = offered
                position.scrollTo(edge: .top)
            }
            // It comes above the field, where the focus stays.
            .onChange(of: isOpen) {
                if isOpen { speak(String(localized: "\(offered.count) suggestions")) }
            }
    }

    private func list(_ shown: [Suggestion]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(shown, id: \.self) { suggestion in
                    SuggestionRow(suggestion: suggestion, account: account) {
                        suggestions.take(suggestion)
                    }
                    .frame(height: rowHeight)
                }
            }
            .padding(.vertical, Self.margin)
            // Only the panel moves when others are offered.
            .animation(nil, value: shown)
        }
        .scrollPosition($position)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.never)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 24, style: .continuous) }

    /// The same for all, so that the panel knows its height without measuring them.
    private var rowHeight: CGFloat { max(Self.leastRowHeight, scaledRowHeight) }

    private func height(for count: Int) -> CGFloat {
        guard count > 0 else { return 0 }
        return min(Self.mostHeight, CGFloat(count) * rowHeight + 2 * Self.margin)
    }

    private func update() { suggestions.update(isWriting: isWriting) }
}

private struct SuggestionRow: View {
    let suggestion: Suggestion
    let account: OpenAccount
    let take: () -> Void

    var body: some View {
        Button(action: take) {
            Row(name: title, line: line) {
                picture.frame(width: Self.side, height: Self.side)
            } mark: {
                EmptyView()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: line.isEmpty ? title : "\(title), \(line)"))
        .accessibilityIdentifier("suggestion")
    }

    private static let side: CGFloat = 36

    private var title: String {
        switch suggestion {
        case .person(_, let name, _): name
        case .everyone: "@everyone"
        case .emoji(_, let name): ":\(name):"
        }
    }

    private var line: String {
        switch suggestion {
        case .person(_, _, let username): username.map { "@" + $0 } ?? ""
        case .everyone: String(localized: "Notify everyone in this channel")
        case .emoji(.custom, _): String(localized: "Server emoji")
        case .emoji(.unicode, _): String(localized: "Emoji")
        }
    }

    @ViewBuilder private var picture: some View {
        switch suggestion {
        case .person(let userId, let name, _):
            Tile(name: name, size: Self.side, picture: .userAvatar(user: userId), account: account)
        case .everyone:
            Image(decorative: "members")
                .foregroundStyle(Color.papoMuted)
                .frame(width: Self.side, height: Self.side)
                .background(Color.papoTile, in: .rect(cornerRadius: 12, style: .continuous))
        case .emoji(.custom(let id), _):
            EmojiPicture(emojiId: id, side: 30, account: account)
        case .emoji(.unicode(let glyph), _):
            Text(verbatim: glyph).font(.system(size: 28))
        }
    }
}
