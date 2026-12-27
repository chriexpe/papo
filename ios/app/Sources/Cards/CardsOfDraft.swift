//! The chip over the field that says how many cards go with the message, and opens them.

import PapoModel
import SwiftUI

struct CardsChip: View {
    let composer: Composer
    let open: () -> Void

    var body: some View {
        let broken = Set(composer.cardIssues.map(\.embedIndex)).count
        Button(action: open) {
            HStack(spacing: 6) {
                Image(decorative: broken > 0 ? "warning" : "stack").imageScale(.small)
                Text(verbatim: broken > 0 ? needsAttention(broken) : count).lineLimit(1)
                Image(decorative: "chevron-right").imageScale(.small)
            }
            .font(.subheadline)
            .foregroundStyle(broken > 0 ? Color.papoDangerText : .primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Color.papoTile, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .accessibilityIdentifier("cards-chip")
    }

    private var count: String {
        let count = composer.draft.cards.count
        return count == 1
            ? String(localized: "1 custom embed") : String(localized: "\(count) custom embeds")
    }

    private func needsAttention(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 embed needs attention")
            : String(localized: "\(count) embeds need attention")
    }
}

extension View {
    /// Opens the cards of the message that is being written.
    func writesCards(
        isPresented: Binding<Bool>, for composer: Composer, of account: OpenAccount
    ) -> some View {
        sheet(isPresented: isPresented) {
            // The sheet is made anew with every change of the draft; what it began with it says itself.
            CardsEditor(
                cards: composer.draft.cards, account: account, files: CardFiles(of: composer)
            ) { cards, before in composer.write(cards, insteadOf: before) }
        }
    }
}
