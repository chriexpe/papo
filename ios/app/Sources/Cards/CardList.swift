//! The cards of a message as they will look. Each opens its page, is moved by holding it and goes with a
//! swipe.

import PapoFFI
import PapoModel
import SwiftUI

struct CardList: View {
    @Binding var cards: [WrittenCard]
    let account: OpenAccount
    let files: CardFiles
    let issues: [FfiEmbedInputIssue]
    let issuesOf: (WrittenCard.ID) -> [FfiEmbedInputIssue]
    let add: () -> Void

    var body: some View {
        List {
            Section {
                ForEach(cards) { card in
                    NavigationLink(value: card.id) {
                        VStack(alignment: .leading, spacing: 8) {
                            CardPreview(card: card, account: account, files: files)
                            ForEach(issuesOf(card.id).withoutRepeats, id: \.self) {
                                CardIssueLine(issue: $0)
                            }
                        }
                    }
                    .accessibilityIdentifier("written-card")
                    .settingsRow()
                }
                .onMove { cards.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { cards.remove(atOffsets: $0) }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if cards.isEmpty { Text("No custom embeds. Apply to remove them.") }
                    ForEach(issues.filter(\.isAboutAll), id: \.self) { CardIssueLine(issue: $0) }
                }
            }
            if cards.count < [WrittenCard].most {
                Section {
                    Button(action: add) {
                        Label("Add card", image: "plus").frame(minHeight: 44)
                    }
                    .tint(.papoLink)
                    .accessibilityIdentifier("add-card")
                    .settingsRow()
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .screenGround(.sidebar)
    }
}

/// How a card will look. Nothing that it links to is fetched for that.
struct CardPreview: View {
    let card: WrittenCard
    let account: OpenAccount
    let files: CardFiles

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let preview = card.preview(files: files.all) {
                LinkPreviewView(preview: preview, account: account, reader: nil)
                    // It is no message: a tap on it must not open a page.
                    .allowsHitTesting(false)
            }
            if card.hasMedia {
                Label("Pictures and videos show once it’s sent.", image: "image")
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
            } else if card.isBlank {
                Text("Nothing in it yet").foregroundStyle(Color.papoMuted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
