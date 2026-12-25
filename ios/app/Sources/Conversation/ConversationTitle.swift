//! What the pill at the top of a conversation holds: the way back, the name of the channel or person,
//! the buttons of what belongs to it, and what it is about, which unfolds over the messages.

import SwiftUI

struct ConversationTitle: View {
    /// How much of the screen the pill takes with only its title row, and the gap below it.
    static let room: CGFloat = 62

    /// Nil until the account's channels and direct conversations are known.
    let subject: ConversationSubject?
    @Binding var topicShown: Bool
    /// Nil for a conversation that is gone, as is `showPins`.
    let showSearch: (() -> Void)?
    let showPins: (() -> Void)?
    let showPeople: () -> Void
    let back: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// What a longer name has at least, before buttons give way to it.
    @ScaledMetric(relativeTo: .headline) private var leastName: CGFloat = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // On the narrowest iPhone and in large text, four buttons leave the name no room.
            ViewThatFits(in: .horizontal) {
                row {
                    if let showPins {
                        IconButton("pin", "Pinned messages", action: showPins)
                            .accessibilityIdentifier("pins")
                    }
                    IconButton("members", "Community members", action: showPeople)
                        .accessibilityIdentifier("people")
                }
                if let showPins {
                    row { more(showPins: showPins) }
                }
            }
            .padding(.horizontal, 5)
            .frame(minHeight: 54)
            if topicShown {
                AtMost(height: 160) {
                    ViewThatFits(in: .vertical) {
                        words
                        ScrollView { words }
                    }
                }
                .transition(.blurReplace)
            }
        }
    }

    private func row(@ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 0) {
            IconButton("chevron-left", "Back", action: back)
                .accessibilityIdentifier("back")
            NameRoom(least: leastName) { title }
            if let showSearch {
                IconButton("search", "Search", action: showSearch)
                    .accessibilityIdentifier("open-search")
            }
            buttons()
        }
    }

    /// The buttons that gave way.
    private func more(showPins: @escaping () -> Void) -> some View {
        MenuButton(
            name: String(localized: "More"), identifier: "more", past: .bottom,
            menu: {
                let pins = UIAction(
                    title: String(localized: "Pinned messages"), image: UIImage(named: "pin"),
                    handler: { _ in showPins() })
                let people = UIAction(
                    title: String(localized: "Community members"),
                    image: UIImage(named: "members"), handler: { _ in showPeople() })
                return UIMenu(children: [pins, people])
            },
            label: { Image(decorative: "more").frame(width: 44, height: 44) })
    }

    private var title: some View {
        Button {
            withAnimation(reducesMotion ? .smooth : .bouncy(duration: 0.45)) {
                topicShown.toggle()
            }
        } label: {
            Text(verbatim: subject?.name ?? "")
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("title")
    }

    private var hint: LocalizedStringKey {
        switch subject {
        case .person: topicShown ? "Hide details" : "Show details"
        default: topicShown ? "Hide channel description" : "Show channel description"
        }
    }

    private var words: some View {
        Group {
            switch subject {
            case .person(_, let name):
                Text("Direct conversation with \(Text(verbatim: name)).")
            case .channel(let channel) where channel.topic?.isEmpty == false:
                Text(verbatim: channel.topic ?? "")
            default:
                Text("No channel description yet.")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.papoMuted)
        .padding(.leading, 53)
        .padding([.trailing, .bottom], 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("topic")
    }
}

/// Gives the name of the conversation the room that is left. Ideally that is what it needs, or
/// `least` of it.
private nonisolated struct NameRoom: Layout {
    let least: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        guard let name = subviews.first else { return .zero }
        guard let width = proposal.width else {
            let ideal = name.sizeThatFits(.unspecified)
            return CGSize(width: min(ideal.width, least), height: ideal.height)
        }
        return name.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
