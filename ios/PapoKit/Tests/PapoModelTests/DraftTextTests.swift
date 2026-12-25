import PapoFFI
import Testing

@testable import PapoModel

@Suite struct DraftTextTests {
    private let ana = "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab"
    private let sam = "1b6f5f8e-2a3c-4d1e-9f00-1234567890ab"

    /// Text with the caret at its end.
    private func draft(_ text: String) -> DraftText {
        DraftText(FfiDecodedMentions(text: text, bindings: []))
    }

    private func mention(_ userId: String, _ words: String, at start: Int) -> FfiComposerMention {
        FfiComposerMention(
            userId: userId,
            range: FfiTextRange(utf16: start..<(start + words.utf16.count)),
            text: words)
    }

    /// The words each mention covers, which must stay the ones it was made with.
    private func covered(_ draft: DraftText) -> [String] {
        let units = Array(draft.text.utf16)
        return draft.mentions.map { String(decoding: units[$0.range.utf16], as: UTF16.self) }
    }

    @Test func aPickedPersonReplacesTheQueryAndLeavesOneSpace() throws {
        var draft = draft("hi @An   there")
        draft.select(6..<6)
        let query = try #require(draft.analysis?.mention)
        draft.mention(userId: ana, name: "Ana", replacing: query.range.utf16)
        #expect(draft.text == "hi @Ana there")
        #expect(draft.selectionUtf16 == 8..<8)
        #expect(draft.mentions == [mention(ana, "@Ana", at: 3)])
        #expect(draft.analysis?.mention == nil)
    }

    @Test func mentionsStayWithTheirWordsBesideEmoji() {
        var draft = draft("🙂 @An")
        draft.mention(userId: ana, name: "Ana", replacing: 3..<6)
        draft.edit(to: "hello 👨‍👩‍👧 " + draft.text)
        #expect(draft.mentions.map(\.userId) == [ana])
        #expect(covered(draft) == ["@Ana"])
        #expect(draft.wireText.contains(ana))
    }

    @Test func emojiGoInAtTheCaretOneAfterAnother() {
        var draft = draft("ab")
        draft.select(1..<1)
        draft.put("👩‍👩‍👧")
        draft.put("🇧🇷")
        draft.put(":cat:")
        #expect(draft.text == "a👩‍👩‍👧🇧🇷:cat:b")
        let end = "a👩‍👩‍👧🇧🇷:cat:".utf16.count
        #expect(draft.selectionUtf16 == end..<end)
    }

    @Test func anEmojiTakesThePlaceOfWhatIsSelected() {
        var draft = draft("a 🇧🇷 b")
        draft.select(2..<6)
        draft.put("🦀")
        #expect(draft.text == "a 🦀 b")
        #expect(draft.selectionUtf16 == 4..<4)
    }

    @Test func anEmojiBesideAMentionLeavesIt() {
        var draft = DraftText()
        draft.mention(userId: ana, name: "Ana", replacing: 0..<0)
        draft.put("🦀")
        draft.select(0..<0)
        draft.put("🦀")
        #expect(draft.text == "🦀@Ana 🦀")
        #expect(covered(draft) == ["@Ana"])
    }

    @Test func removingOneOfTwoEqualNamesRemovesTheOneThatWasSelected() {
        for (selection, left) in [(0..<5, sam), (5..<10, ana)] {
            var draft = DraftText(
                FfiDecodedMentions(
                    text: "@Sam @Sam ",
                    bindings: [mention(ana, "@Sam", at: 0), mention(sam, "@Sam", at: 5)]))
            draft.select(selection)
            draft.edit(to: "@Sam ")
            #expect(draft.mentions == [mention(left, "@Sam", at: 0)])
        }
    }

    @Test func changingOrContinuingANameEndsItsMention() {
        var draft = draft("")
        draft.mention(userId: ana, name: "Ana", replacing: 0..<0)
        for edited in ["@An ", "@Anna ", "@Ana", "x@Ana "] {
            var changed = draft
            changed.edit(to: edited)
            #expect(changed.mentions.isEmpty == (edited != "@Ana"), "\(edited)")
        }
        draft.edit(to: "@Ana, hi")
        #expect(covered(draft) == ["@Ana"])
        draft.edit(to: "@Anahi")
        #expect(draft.mentions.isEmpty)
    }

    @Test func aStoredMentionBesideALetterSurvivesEditsElsewhere() {
        var draft = DraftText(
            FfiDecodedMentions(text: "a@Anab", bindings: [mention(ana, "@Ana", at: 1)]))
        draft.edit(to: "a@Anab!")
        #expect(covered(draft) == ["@Ana"])
    }

    @Test func anAccentTypedAsItsOwnCharacterIsAChange() {
        var draft = draft("e\u{301} @An")
        draft.mention(userId: ana, name: "Ana", replacing: 3..<6)
        draft.edit(to: "\u{e9} @Ana ")
        #expect(draft.text.utf16.count == 7)
        #expect(covered(draft) == ["@Ana"])
    }

    @Test func nothingIsSuggestedWhileTextIsSelected() {
        var draft = draft("hi @An")
        #expect(draft.analysis?.mention != nil)
        draft.select(3..<6)
        #expect(draft.analysis != nil && draft.analysis?.mention == nil)
    }

    @Test func earlierTextGoesInFrontWithBothSetsOfMentions() {
        var draft = draft("")
        draft.mention(userId: ana, name: "Ana", replacing: 0..<0)
        var earlier = self.draft("")
        earlier.mention(userId: sam, name: "Sam", replacing: 0..<0)
        draft.prepend(earlier)
        #expect(draft.text == "@Sam \n@Ana ")
        #expect(draft.mentions.map(\.userId) == [sam, ana])
        #expect(covered(draft) == ["@Sam", "@Ana"])
        #expect(draft.selectionUtf16 == 11..<11)
    }

    @Test func aSelectionOfTheFieldCountsInUtf16() {
        var draft = draft("a🙂b")
        let text = draft.text
        draft.select(text.index(after: text.startIndex)..<text.index(before: text.endIndex))
        #expect(draft.selectionUtf16 == 1..<3)
        draft.select(text.endIndex..<text.endIndex)
        #expect(draft.selectionUtf16 == 4..<4)
    }

    @Test func aSelectionFromBeforeTheTextChangedMovesNothing() {
        var draft = draft("a🙂")
        draft.select(1..<1)
        let longer = "a🙂 and much more"
        draft.select(longer.endIndex..<longer.endIndex)
        #expect(draft.selectionUtf16 == 1..<1)
        // Between the halves of the emoji here.
        let other = "abc"
        let within = other.index(other.startIndex, offsetBy: 2)
        draft.select(within..<within)
        #expect(draft.selectionUtf16 == 1..<1)
    }
}
