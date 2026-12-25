//! What a row shows of a text whose link has a card, in each of the ways that a person can choose.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct RowTextTests {
    @Test(.timeLimit(.minutes(1)))
    func aLinkAloneIsWholeOrOnOneLineOrLeftToItsCard() async throws {
        try await withCard(.post) { _, row in
            guard case .paragraph(let written)? = row.text[.whole].blocks.first,
                case .oneLine(let cut)? = row.text[.oneLine].blocks.first
            else {
                Issue.record("the link was expected in two ways")
                return
            }
            #expect(written.map(\.link) == cut.map(\.link) && written.first?.link != nil)
            #expect(row.text[.whole].blocks.count == 1 && row.text[.oneLine].blocks.count == 1)
            #expect(row.text[.inCard].blocks.isEmpty)
            // A copy is what was written, however it is drawn.
            #expect(row.links.count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func onlyACardThatStandsForItsLinkSaysWhereItLeads() async throws {
        try await withCard(.post) { _, row in
            let card = try #require(row.previews.first?.card)
            #expect(card.beside(.inCard).address != nil && card.beside(.inCard).parts == card.parts)
            for links in [CardLinks.whole, .oneLine] {
                let other = card.beside(links)
                #expect(other.address == nil)
                #expect(other.parts == card.parts.filter { $0 != .address })
            }
        }
    }

    @Test func aTextWithoutACardIsTheSameInEveryWay() {
        let content = parseMessageContent(source: "https://papo.example/a")
        let text = RowText(content.blocks(), of: content, in: nil)
        #expect(CardLinks.allCases.allSatisfy { text[$0] == text[.whole] })
        #expect(text[.whole].blocks.count == 1)
    }

    /// Each piece would be a view, so the whole text is one paragraph, and no line of it is cut.
    @Test func aTextOfThousandsOfPiecesHasNoLineToCut() {
        let blocks = parseMessageContent(source: String(repeating: "a\n\n", count: 2700)).blocks()
        let text = MessageText(FfiCardText(blocks: blocks, singleLines: [0]))
        #expect(text == MessageText(blocks))
    }
}
