//! What the pill at the top of a conversation holds: the way back, the channel's name, and its topic,
//! which unfolds over the messages.

import SwiftUI

struct ConversationTitle: View {
    /// How much of the screen the pill takes with only its title row, and the gap below it.
    static let room: CGFloat = 62

    /// The channel's, as the server has them.
    let name: String
    let topic: String?
    @Binding var topicShown: Bool
    let back: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                IconButton("chevron-left", "Back", action: back)
                    .accessibilityIdentifier("back")
                title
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

    private var title: some View {
        Button {
            withAnimation(reducesMotion ? .smooth : .bouncy(duration: 0.45)) {
                topicShown.toggle()
            }
        } label: {
            Text(verbatim: name)
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(topicShown ? "Hide channel description" : "Show channel description")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("title")
    }

    private var words: some View {
        Group {
            if let topic, !topic.isEmpty {
                Text(verbatim: topic)
            } else {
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

/// As high as its one view, up to a limit. A frame with a greatest height is always that high.
private nonisolated struct AtMost: Layout {
    let height: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let limited = ProposedViewSize(
            width: proposal.width, height: min(proposal.height ?? height, height))
        return subviews.first?.sizeThatFits(limited) ?? .zero
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
