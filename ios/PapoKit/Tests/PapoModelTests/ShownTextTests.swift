import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ShownTextTests {
    /// `text` with the caret at `caret`, or at its end.
    private func draft(_ text: String, caret: Int? = nil) -> DraftText {
        var draft = DraftText(FfiDecodedMentions(text: text, bindings: []))
        if let caret { draft.select(caret..<caret) }
        return draft
    }

    private func named(_ names: String..., in text: String) -> [NamedEmoji] {
        var start = text.startIndex
        return names.compactMap { name in
            guard let found = text.range(of: name, range: start..<text.endIndex) else { return nil }
            start = found.upperBound
            let offset = found.lowerBound.utf16Offset(in: text)
            return NamedEmoji(id: name, name: name, range: offset..<(offset + name.utf16.count))
        }
    }

    private let text = "🦀 :cat::grape_soda: é :cat:"
    private var shown: ShownText {
        ShownText(of: draft(text), drawing: named(":cat:", ":grape_soda:", ":cat:", in: text))
    }

    @Test func eachEmojiIsOneCharacterAndTheNamesComeBack() {
        #expect(shown.text == "🦀 \u{FFFC}\u{FFFC} é \u{FFFC}")
        #expect(shown.emoji.map(\.offset) == [3, 4, 8])
        #expect(shown.emoji.map(\.name) == [":cat:", ":grape_soda:", ":cat:"])
        #expect(shown.written.utf16.elementsEqual(text.utf16))
    }

    @Test func aPlaceIsTheSameOneInBothTexts() {
        // In front of and behind each emoji, and at both ends.
        for (shownPlace, writtenPlace) in [(0, 0), (3, 3), (4, 8), (5, 20), (8, 23), (9, 28)] {
            let place = shownPlace..<shownPlace
            #expect(shown.writtenRange(place) == writtenPlace..<writtenPlace)
            #expect(shown.shownRange(writtenPlace..<writtenPlace) == place)
        }
        #expect(shown.shownRange(5..<10) == 4..<5, "inside a name means behind its picture")
    }

    @Test func whatIsSelectedIsWrittenWithTheNames() {
        #expect(shown.written(in: 3..<5) == ":cat::grape_soda:")
        #expect(shown.written(in: 4..<8) == ":grape_soda: é ")
        #expect(shown.written(in: 0..<0) == "")
    }

    @Test func aNameWithTheCaretInItStaysAName() {
        let text = "a :cat: b"
        let cat = named(":cat:", in: text)
        for caret in [0, 2, 7, 9] {
            #expect(ShownText(of: draft(text, caret: caret), drawing: cat).emoji.count == 1)
        }
        for caret in 3...6 {
            #expect(ShownText(of: draft(text, caret: caret), drawing: cat).text == text)
        }
        var selected = draft(text)
        selected.select(0..<4)
        #expect(ShownText(of: selected, drawing: cat).emoji.isEmpty)
        selected.select(0..<9)
        #expect(ShownText(of: selected, drawing: cat).emoji.count == 1)
    }

    @Test func aPictureThatIsDeletedTakesItsWholeNameWithIt() {
        let text = "a :cat::cat: b"
        var draft = draft(text, caret: 7)
        // The first of two that are the same, whose character is gone from what the field shows.
        let second = ShownText.Emoji(offset: 2, id: ":cat:", name: ":cat:")
        draft.edit(to: ShownText(text: "a \u{FFFC} b", emoji: [second]).written)
        #expect(draft.text == "a :cat: b")
        #expect(draft.selectionUtf16 == 2..<2)
    }

    @Test func aTextWithoutEmojiIsShownAsItIs() {
        for text in ["", "10:30", "e\u{301}", "\u{FFFC}"] {
            let shown = ShownText(of: draft(text), drawing: [])
            #expect(shown.text.utf16.elementsEqual(text.utf16) && shown.written == text)
            let end = text.utf16.count
            #expect(shown.writtenRange(0..<end) == 0..<end && shown.shownRange(0..<end) == 0..<end)
        }
    }

    @Test func twoTextsThatOnlyReadTheSameAreDifferent() {
        #expect(ShownText(text: "\u{e9}", emoji: []) != ShownText(text: "e\u{301}", emoji: []))
        #expect(shown == shown)
        #expect(shown != ShownText(text: shown.text, emoji: []))
    }
}
