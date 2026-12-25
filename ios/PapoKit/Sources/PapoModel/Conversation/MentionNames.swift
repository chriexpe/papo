//! What the people that a message mentions are called just now, and its text in plain words with
//! those names in it: for copying and for VoiceOver.

public import PapoFFI

public struct MentionNames: Hashable, Sendable {
    private let names: [String: String]
    private let nobody: String

    /// `nobody` stands for a person whom the server does not know: "@unknown".
    public init(names: [String: String], nobody: String) {
        self.names = names
        self.nobody = nobody
    }

    /// With the @ before it.
    public subscript(userId: String) -> String { names[userId].map { "@" + $0 } ?? nobody }

    public func knows(_ userId: String) -> Bool { names[userId] != nil }

    public static let everyone = "@everyone"
}

extension People {
    /// The names of those `userIds` that the server knows.
    public func names(of userIds: Set<String>, nobody: String) -> MentionNames {
        let known = userIds.compactMap { id in name(of: id).map { (id, $0) } }
        return MentionNames(names: Dictionary(uniqueKeysWithValues: known), nobody: nobody)
    }
}

extension MessageText.Run {
    public func words(_ names: MentionNames) -> String {
        switch content {
        case .text(let text), .code(let text): text
        case .person(let id): names[id]
        case .everyone: MentionNames.everyone
        case .emoji(_, let name): name
        }
    }
}

extension [MessageText.Run] {
    /// Their text in plain words. `spoiler` gives what stands for the words of one spoiler.
    public func words(
        _ names: MentionNames, spoiler: (_ index: Int, _ words: String) -> String
    ) -> String {
        chunked(by: \.spoiler).map { index, runs in
            let words = runs.map { $0.words(names) }.joined()
            return index.map { spoiler($0, words) } ?? words
        }.joined()
    }

    private func chunked(by key: (MessageText.Run) -> Int?) -> [(Int?, [MessageText.Run])] {
        reduce(into: []) { chunks, run in
            if let last = chunks.last, last.0 == key(run) {
                chunks[chunks.count - 1].1.append(run)
            } else {
                chunks.append((key(run), [run]))
            }
        }
    }
}

extension MessageText {
    /// A whole message for the clipboard: as it is drawn, without Markdown. Spoilers keep their
    /// marks, so that they are hidden again where the text is pasted into Papo.
    public static func copied(_ blocks: [FfiBlock], _ names: MentionNames) -> String {
        MessageTextReader.lines(of: blocks).words(names) { _, words in "||\(words)||" }
    }
}

extension [FfiSnippetPart] {
    /// Everyone they mention.
    public var mentioned: Set<String> {
        Set(
            compactMap { part in
                if case .mention(.user(let id)) = part { id } else { nil }
            })
    }

    /// The beginning of an original message on one line. `spoiler` stands for a hidden part.
    public func words(_ names: MentionNames, spoiler: String) -> String {
        map { part in
            switch part {
            case .text(let text): text
            case .mention(.user(let id)): names[id]
            case .mention(.everyone): MentionNames.everyone
            case .customEmoji(_, let name): name
            case .spoiler: spoiler
            }
        }.joined()
    }
}
