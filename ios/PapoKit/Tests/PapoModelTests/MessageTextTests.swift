import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct MessageTextTests {
    private let names = MentionNames(names: ["ana": "Ana"], nobody: "@unknown")

    private func text(_ source: String) -> MessageText {
        MessageText(parseMessageContent(source: source).blocks())
    }

    private func copied(_ source: String) -> String {
        MessageText.copied(parseMessageContent(source: source).blocks(), names)
    }

    private func paragraph(_ text: MessageText) -> [MessageText.Run] {
        if case .paragraph(let runs)? = text.blocks.first { runs } else { [] }
    }

    private func mention(_ id: String) -> FfiInline {
        .mention(
            target: .user(userId: id), raw: "<@\(id)>",
            style: FfiTextStyle(bold: false, italic: false, strikethrough: false))
    }

    @Test func onlySomeoneWithANameIsKnown() {
        #expect(names.knows("ana") && names["ana"] == "@Ana")
        #expect(!names.knows("bo") && names["bo"] == "@unknown")
    }

    @Test func runsKeepTheirStyleAndWhereTheyLead() throws {
        let runs = paragraph(text("plain **bold** `code` [a link](https://papo.example/a)"))
        #expect(runs.first { $0.isBold }?.content == .text("bold"))
        #expect(runs.contains { $0.content == .code("code") })
        let link = try #require(runs.first { $0.link != nil })
        #expect(link.content == .text("a link"))
        #expect(link.link?.absoluteString == "https://papo.example/a")
    }

    @Test func aLinkThatIsNotSafeIsOnlyText() {
        #expect(paragraph(text("[a link](javascript:alert)")).allSatisfy { $0.link == nil })
    }

    @Test func nobodyCanWriteALinkThatOpensAProfile() throws {
        let person = try #require(PersonLink.url(to: "ana"))
        #expect(paragraph(text("[a link](\(person))")).allSatisfy { $0.link == nil })
    }

    @Test func linesThatLookTheSameAreOneRun() {
        let runs = paragraph(text("a\nb\n**c**\nd"))
        #expect(runs.map(\.content) == [.text("a\nb\n"), .text("c"), .text("\nd")])
        #expect(paragraph(text("||a|| ||b||")).map(\.spoiler) == [0, nil, 1])
    }

    @Test func eachSpoilerIsHiddenByItself() {
        let runs = paragraph(text("a ||b|| c ||**d** e||"))
        #expect(runs.spoilers == [0, 1])
        #expect(runs.filter { $0.spoiler == 1 }.map { $0.words(names) }.joined() == "d e")
        let spoken = runs.words(names) { index, _ in "<\(index)>" }
        #expect(spoken == "a <0> c <1>")
    }

    @Test func mentionsTakeThePresentName() {
        let text = MessageText([.paragraph(inlines: [mention("ana"), mention("bia")])])
        #expect(text.mentioned == ["ana", "bia"])
        #expect(paragraph(text).words(names) { _, words in words } == "@Ana@unknown")
    }

    @Test func aSnippetNamesPeopleAndKeepsSpoilersHidden() {
        let parts: [FfiSnippetPart] = [
            .mention(target: .user(userId: "ana")), .text(text: " has "), .spoiler,
            .customEmoji(id: "1", raw: ":cat:"), .mention(target: .everyone),
        ]
        #expect(parts.mentioned == ["ana"])
        #expect(parts.words(names, spoiler: "▮▮▮") == "@Ana has ▮▮▮:cat:@everyone")
    }

    @Test func aCopyIsWhatTheRowShows() {
        #expect(copied("# Title\n**bold** and `code`") == "Title\nbold and code")
        #expect(copied("- one\n- two\n  1. deep") == "• one\n• two\n1. deep")
        #expect(copied("9. nine\n10. ten") == "9. nine\n10. ten")
        #expect(copied("- [x] done\n- [ ] not") == "☑ done\n☐ not")
        #expect(copied("> quoted") == "quoted")
        #expect(copied("a ||secret|| b") == "a ||secret|| b")
        #expect(copied("| a | b |\n| - | - |\n| 1 | 2 |") == "a\tb\n1\t2")
        #expect(copied("```rust\nlet x = 1;\n```") == "let x = 1;")
    }

    @Test func aTableKeepsItsAlignment() throws {
        guard
            case .table(let header, let rows)? = text("| a | b |\n| - | -: |\n| 1 | 2 |").blocks
                .first
        else {
            Issue.record("not a table")
            return
        }
        #expect(header.map(\.alignment) == [.left, .right])
        #expect(rows.count == 1 && rows[0].map { $0.runs.words(names) { $1 } } == ["1", "2"])
    }

    /// Each of these would take thousands of views, or columns of no width at all.
    @Test func aMessageOfThousandsOfPiecesIsPlainLines() {
        let row = { (cell: String) in String(repeating: "|" + cell, count: 1000) + "|" }
        for source in [
            String(repeating: "a\n\n", count: 2700), String(repeating: "- a\n", count: 2000),
            row("a") + "\n" + row("-"),
        ] {
            let text = text(source)
            #expect(text.blocks.count == 1 && paragraph(text).count == 1)
            #expect(paragraph(text).words(names) { $1 } == copied(source))
        }
    }

    @Test func deepNestingStopsMovingIn() {
        func depth(_ blocks: [MessageText.Block]) -> Int {
            blocks.map { block in
                switch block {
                case .quote(let inner): 1 + depth(inner)
                case .list(let items): 1 + (items.map { depth($0.blocks) }.max() ?? 0)
                default: 0
                }
            }.max() ?? 0
        }
        let source = String(repeating: "> ", count: 40) + "deep"
        #expect(depth(text(source).blocks) == MessageTextReader.mostNested)
        #expect(copied(source) == "deep")
    }

    @Test func hundredsOfEmojiAreMostlyNames() {
        let emoji = FfiInline.customEmoji(id: "1", raw: ":cat:")
        let runs = paragraph(
            MessageText([.paragraph(inlines: Array(repeating: emoji, count: 300))]))
        #expect(runs.count { $0.content == .emoji(id: "1", name: ":cat:") } == 100)
        #expect(runs.last?.content == .text(String(repeating: ":cat:", count: 200)))
    }

    @Test func onlyAFewEmojiOfTheServersAloneAreLarge() {
        func isLarge(_ inlines: [FfiInline]) -> Bool {
            MessageText([.paragraph(inlines: inlines)]).isLargeEmoji
        }
        let emoji = FfiInline.customEmoji(id: "1", raw: ":cat:")
        let plain = FfiTextStyle(bold: false, italic: false, strikethrough: false)
        let space = FfiInline.text(text: " ", style: plain, link: nil)
        #expect(isLarge([emoji]))
        #expect(isLarge([emoji, space, emoji, space, emoji]))
        #expect(!isLarge([emoji, emoji, emoji, emoji]))
        #expect(!isLarge([emoji, .text(text: "hi", style: plain, link: nil)]))
        #expect(!isLarge([.spoiler(children: [emoji])]))
        #expect(!isLarge([]))
        #expect(!text("🎉").isLargeEmoji)
    }
}
