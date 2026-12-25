//! What is offered while an @ or a : is typed: the people and the emoji that what follows it may name,
//! and putting the chosen one in its place. What asks for them, who can be mentioned, and which fits
//! best are the SDK's.

public import Observation
public import PapoFFI

public enum Suggestion: Hashable, Sendable {
    /// `username` tells two people of the same name apart.
    case person(userId: String, name: String, username: String?)
    /// All who read the channel. Only for an account that may notify them.
    case everyone
    /// `name` is the one that it has between two colons.
    case emoji(FfiReactionEmoji, name: String)
}

/// The suggestions for one composer. Keep them for as long as its conversation shows.
@MainActor
@Observable
public final class Suggestions {
    /// The best one first. Empty while nothing asks for any.
    public private(set) var offered: [Suggestion] = []

    @ObservationIgnored private let composer: Composer
    @ObservationIgnored private let emojis: CustomEmojis

    /// As many as the SDK finds of people.
    private static let mostEmoji: UInt32 = 50

    public init(for composer: Composer, of account: OpenAccount) {
        self.composer = composer
        emojis = account.emojis
    }

    /// Looks at what the caret is behind now. Call it when the text, the caret or `isWriting` changes:
    /// a field without the focus has no caret.
    public func update(isWriting: Bool) {
        let found = isWriting ? find(for: composer.text) : []
        if found != offered { offered = found }
    }

    /// Puts one in the place of what asked for it, in the message or in an edit.
    public func take(_ suggestion: Suggestion) {
        composer.editText { $0.take(suggestion) }
    }

    private func find(for text: DraftText) -> [Suggestion] {
        guard let analysis = text.analysis else { return [] }
        let people = analysis.mentionOutsideCode.map { findPeople(called: $0.text) } ?? []
        guard people.isEmpty, let query = analysis.emojiOutsideCode else { return people }
        return emojis.find(query.text, limit: Self.mostEmoji)
            .map { .emoji($0.emoji, name: $0.name) }
    }

    private func findPeople(called query: String) -> [Suggestion] {
        let found = try? composer.session.mentionSuggestions(
            channelId: composer.channelId, query: query)
        // Refused only once the session is closed.
        return (found ?? []).map(Suggestion.init)
    }
}

extension Suggestion {
    init(_ found: FfiMentionSuggestion) {
        switch found.target {
        case .user(let id): self = .person(userId: id, name: found.name, username: found.username)
        case .everyone: self = .everyone
        }
    }
}

extension DraftText {
    /// Puts `suggestion` in the place of what the caret is behind, with a space after it. Does nothing
    /// when that asks for no such thing any more.
    mutating func take(_ suggestion: Suggestion) {
        guard let analysis else { return }
        switch suggestion {
        case .person(let userId, let name, _):
            guard let query = analysis.mentionOutsideCode else { return }
            mention(userId: userId, name: name, replacing: query.range.utf16)
        case .everyone:
            guard let query = analysis.mentionOutsideCode else { return }
            // The server finds these words by itself.
            insert("@everyone", replacing: query.range.utf16)
        case .emoji(let emoji, let name):
            guard let query = analysis.emojiOutsideCode else { return }
            insert(emoji.written(name: name), replacing: query.range.utf16)
        }
    }
}

extension FfiReactionEmoji {
    fileprivate func written(name: String) -> String {
        switch self {
        case .unicode(let glyph): glyph
        case .custom: ":\(name):"
        }
    }
}

extension FfiComposerAnalysis {
    /// Nil inside code, where a mention would show as the ID that it is sent as.
    fileprivate var mentionOutsideCode: FfiComposerQuery? {
        mention.flatMap { isInCode($0) ? nil : $0 }
    }

    /// Nil inside code, where a name in colons stays what it is.
    fileprivate var emojiOutsideCode: FfiComposerQuery? {
        emoji.flatMap { isInCode($0) ? nil : $0 }
    }

    private func isInCode(_ query: FfiComposerQuery) -> Bool {
        preview.contains { span in
            switch span.kind {
            case .code, .codeBlock: span.range.utf16.overlaps(query.range.utf16)
            default: false
            }
        }
    }
}
