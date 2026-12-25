import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct NamedEmojiTests {
    /// The emoji of a server that has "cat" and "grape_soda".
    private func withEmojis(_ body: (CustomEmojis) throws -> Void) async throws {
        try await withProofServer { _, session in
            let emojis = CustomEmojis()
            let following = Task { try await emojis.follow(session) }
            try await session.createEmoji("cat")
            try await session.createEmoji("grape_soda")
            try await eventually { emojis.all.count == 2 }
            try body(emojis)
            following.cancel()
            try await following.value
        }
    }

    private func draft(_ text: String, _ mentions: [FfiComposerMention] = []) -> DraftText {
        DraftText(FfiDecodedMentions(text: text, bindings: mentions))
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameIsFoundWhereItWillBeAnEmojiOnceItIsSent() async throws {
        try await withEmojis { emojis in
            for (text, names) in [
                (":cat:", [":cat:"]),
                ("🦀 :cat::grape_soda: é", [":cat:", ":grape_soda:"]),
                ("10:30:cat:", [":cat:"]),
                ("**a :cat:** ||:cat:||\n> :cat:", [":cat:", ":cat:", ":cat:"]),
                ("- :cat:\n\n# :grape_soda:", [":cat:", ":grape_soda:"]),
            ] {
                let found = emojis.named(in: draft(text))
                #expect(found.map(\.name) == names, "\(text)")
                let units = Array(text.utf16)
                #expect(
                    found.map { String(decoding: units[$0.range], as: UTF16.self) } == names,
                    "\(text)")
                #expect(found.allSatisfy { emojis.written(.custom(emojiId: $0.id)) == $0.name })
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameThatStaysANameIsNotFound() async throws {
        try await withEmojis { emojis in
            for text in [
                "", ":", ":cat", ":dog:", ": cat:", ":Cat:", "`:cat:`", "```\n:cat:\n```",
                "[a :cat:](https://a.example)", "https://a.example/:cat:/b",
            ] {
                #expect(emojis.named(in: draft(text)).isEmpty, "\(text)")
            }
            #expect(emojis.named(in: draft("`:cat:` :cat:")).map(\.range) == [8..<13])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func afterAHundredEmojiTheNamesStayNamesAsInTheMessage() async throws {
        try await withEmojis { emojis in
            let found = emojis.named(in: draft(String(repeating: ":cat:", count: 101)))
            #expect(found.count == 100 && found.last?.range == 495..<500)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPersonsNameIsNoEmoji() async throws {
        try await withEmojis { emojis in
            let person = FfiComposerMention(
                userId: "0b6f5f8e-2a3c-4d1e-9f00-1234567890ab",
                range: FfiTextRange(utf16: 0..<6), text: "@:cat:")
            let found = emojis.named(in: draft("@:cat: :cat:", [person]))
            #expect(found.map(\.range) == [7..<12])
        }
    }
}
