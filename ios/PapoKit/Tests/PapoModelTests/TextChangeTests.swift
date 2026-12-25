import Testing

@testable import PapoModel

@Suite struct TextChangeTests {
    @Test func onlyWhatIsDifferentIsReplaced() throws {
        let picked = try #require(TextChange(from: "hi @An there", to: "hi @Ana there"))
        #expect(picked.range == 6..<6 && picked.words == "a" && !picked.isWhole)
        let shorter = try #require(TextChange(from: "one two three", to: "one three"))
        #expect(shorter.range.count == 4 && shorter.words.isEmpty)
        #expect(TextChange(from: "same", to: "same") == nil)
    }

    @Test func aTextThatIsSentLeavesNothing() throws {
        let sent = try #require(TextChange(from: "gone", to: ""))
        #expect(sent.isWhole && sent.range == 0..<4)
        let first = try #require(TextChange(from: "", to: "stored"))
        #expect(first.isWhole && first.words == "stored")
    }

    @Test func aCharacterIsReplacedAsAWhole() throws {
        // Both begin and end with the same units.
        let hands = try #require(TextChange(from: "a👋🏻b", to: "a👋🏿b"))
        #expect(hands.range == 1..<5 && hands.words == "👋🏿")
        let accent = try #require(TextChange(from: "ae", to: "ae\u{301}"))
        #expect(accent.range == 1..<2 && accent.words == "e\u{301}")
        #expect(TextChange(from: "\u{e9}", to: "e\u{301}") != nil)
    }

    @Test func puttingTheWordsInGivesTheOtherText() throws {
        let texts = ["", "🇧🇷", "🇧🇷🇧🇷", "a🇧🇷b", "👨‍👩‍👧", "👨‍👩", "aa", "aaa", "e\u{301}e", "éé"]
        for before in texts {
            for after in texts {
                guard let change = TextChange(from: before, to: after) else {
                    #expect(before.utf16.elementsEqual(after.utf16))
                    continue
                }
                var units = Array(before.utf16)
                units.replaceSubrange(change.range, with: change.words.utf16)
                #expect(units == Array(after.utf16), "\(before) to \(after)")
            }
        }
    }
}
