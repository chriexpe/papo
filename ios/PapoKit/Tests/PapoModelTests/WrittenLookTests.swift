import PapoFFI
import Testing

@testable import PapoModel

@Suite struct WrittenLookTests {
    private func draft(_ text: String, _ mentions: [FfiComposerMention] = []) -> DraftText {
        DraftText(FfiDecodedMentions(text: text, bindings: mentions))
    }

    /// The words of `draft` that have a style like this.
    private func words(
        _ draft: DraftText, where isSo: (WrittenLook.Style) -> Bool
    ) -> [String] {
        let units = Array(draft.text.utf16)
        return WrittenLook(of: draft).runs.filter { isSo($0.style) }
            .map { String(decoding: units[$0.range], as: UTF16.self) }
    }

    @Test func wordsLookAsTheirSignsSayWithTheSigns() {
        let text = draft("🦀 **bold** *italic* ~~gone~~ `code` [pier](https://a.example) plain")
        #expect(words(text) { $0.isBold } == ["**bold**"])
        #expect(words(text) { $0.isItalic } == ["*italic*"])
        #expect(words(text) { $0.isStruckThrough } == ["~~gone~~"])
        #expect(words(text) { $0.isCode } == ["`code`"])
        #expect(words(text) { $0.isLink } == ["[pier](https://a.example)"])
        #expect(words(text) { $0 == WrittenLook.Style() }.last == " plain")
    }

    @Test func oneStyleGoesOnInsideAnother() {
        let text = draft("**a *b* c**")
        #expect(words(text) { $0.isBold && !$0.isItalic } == ["**a ", " c**"])
        #expect(words(text) { $0.isBold && $0.isItalic } == ["*b*"])
    }

    @Test func linesAreHeadingsAndQuotes() {
        let text = draft("# Big\nplain\n\n> said\n\n### Small")
        #expect(words(text) { $0.headingLevel == 1 } == ["# Big"])
        #expect(words(text) { $0.headingLevel == 3 } == ["### Small"])
        #expect(words(text) { $0.isQuoted }.joined().contains("> said"))
    }

    @Test func onlyAPickedPersonAndEveryoneAreMentions() {
        let ana = FfiComposerMention(
            userId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab",
            range: FfiTextRange(utf16: 0..<4), text: "@Ana")
        let text = draft("@Ana @Sam @everyone", [ana])
        #expect(words(text) { $0.isMention } == ["@Ana", "@everyone"])
    }

    @Test func theRunsCoverTheWholeText() {
        for text in ["", "a", "**🧑‍🍳** é", "a\n\n```\ncode"] {
            let runs = WrittenLook(of: draft(text)).runs
            #expect(runs.map(\.range.count).reduce(0, +) == text.utf16.count)
            let gaps = zip(runs, runs.dropFirst())
                .filter { $0.range.upperBound != $1.range.lowerBound }
            #expect(gaps.isEmpty)
        }
    }
}
