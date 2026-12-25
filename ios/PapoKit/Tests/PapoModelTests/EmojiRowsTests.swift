import PapoFFI
import Testing

@testable import PapoModel

@Suite struct EmojiRowsTests {
    private func emoji(_ count: Int) -> [FfiReactionEmoji] {
        (0..<count).map { .custom(emojiId: "\($0)") }
    }

    @Test func aSectionIsAHeadingAndRowsOfEight() {
        var rows = EmojiRows()
        rows.append(emoji(9), as: .mostUsed)
        rows.append(emoji(8), as: .server)

        #expect(rows.rows.map(\.emoji.count) == [0, 8, 1, 0, 8])
        #expect(rows.rows.map(\.section) == [.mostUsed, .mostUsed, .mostUsed, .server, .server])
        #expect(rows.rows[2].emoji == [.custom(emojiId: "8")])
        #expect(Set(rows.rows.map(\.id)).count == 5)
    }

    @Test func aSectionWithoutEmojiIsNotThere() {
        var rows = EmojiRows()
        rows.append([], as: .mostUsed)
        rows.append(emoji(1), as: .server)
        #expect(rows.sections == [.server])
        #expect(rows.start(of: .mostUsed) == nil)
    }

    @Test func whatASearchFindsHasNoHeading() {
        var rows = EmojiRows()
        rows.append(emoji(10), as: .found)
        #expect(rows.rows.map(\.emoji.count) == [8, 2])
    }

    @Test func aRowTellsItsSectionAndASectionItsFirstRow() {
        var rows = EmojiRows()
        #expect(rows.section(atRow: 0) == nil)
        rows.append(emoji(9), as: .mostUsed)
        rows.append(emoji(8), as: .server)

        #expect(rows.start(of: .mostUsed) == 0)
        #expect(rows.start(of: .server) == 3)
        #expect((0...4).map(rows.section(atRow:)) == rows.rows.map(\.section))
        // A list bounces past its ends.
        #expect(rows.section(atRow: -2) == .mostUsed)
        #expect(rows.section(atRow: 90) == .server)
    }
}
