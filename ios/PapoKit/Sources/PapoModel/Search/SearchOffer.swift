//! What the list under a search field offers while the search is written: the filters there are, or
//! what the one that is being typed can mean.

public import PapoFFI

public enum SearchOffer: Equatable, Sendable {
    /// In an empty field.
    case filters([FfiSearchKeyword])
    /// What the filter at the caret can mean, by what is typed of it. Never empty.
    case values([Choice], of: FfiSearchKeyword)
    /// Several are called `name`, which stands elsewhere in the field, and nothing is searched for
    /// until one of them is chosen.
    case which(name: String, [Choice], of: FfiSearchKeyword)

    /// The filter that the choices are for. Nil when a filter is what is chosen.
    var keyword: FfiSearchKeyword? {
        switch self {
        case .values(_, let keyword), .which(_, _, let keyword): keyword
        case .filters: nil
        }
    }

    public struct Choice: Hashable, Sendable {
        public let value: SettledFilter.Value
        /// Of a person or channel, or the word for a date, such as "yesterday". Nil for somebody
        /// without a name, and for a link or file.
        public let name: String?
        public let username: String?
    }
}

/// The filter that the person is writing, or that means several people or channels.
struct OpenFilter: Sendable {
    let filter: FfiSearchFilter
    let isAtCaret: Bool

    private let caret: UInt64

    /// Nil when every filter is clear, and the caret is in none.
    init?(in text: SearchText, read draft: FfiSearchDraft) {
        let filters = draft.snapshot().filters
        if let caret = text.caret.map({ UInt64(text.typedStart + $0) }),
            let filter = filters.first(where: { $0.holds(caret) })
        {
            (self.filter, self.caret, isAtCaret) = (filter, caret, true)
        } else if let filter = filters.first(where: \.isAmbiguous) {
            (self.filter, caret, isAtCaret) = (filter, filter.valueRange.end, false)
        } else {
            return nil
        }
    }

    /// Nil when it can mean nothing that the SDK knows of. `draft` is the one that it was found in.
    /// Blocks, on a large server for long.
    func offer(from draft: FfiSearchDraft) -> SearchOffer? {
        let choices = choices(from: draft)
        guard !choices.isEmpty else { return nil }
        return isAtCaret
            ? .values(choices, of: filter.keyword)
            : .which(name: filter.value, choices, of: filter.keyword)
    }

    private func choices(from draft: FfiSearchDraft) -> [SearchOffer.Choice] {
        switch filter.keyword {
        case .before, .after, .during:
            let suggestions = (try? draft.dateSuggestions(caretUtf16: caret)) ?? []
            return suggestions.map { suggestion in
                SearchOffer.Choice(
                    value: .date(suggestion.date), name: suggestion.binding, username: nil)
            }
        case .from, .in, .mentions, .has:
            let suggestions = (try? draft.suggestions(caretUtf16: caret)) ?? []
            return suggestions.compactMap { suggestion in
                SettledFilter.Value(suggestion.value).map { value in
                    SearchOffer.Choice(
                        value: value, name: suggestion.name, username: suggestion.username)
                }
            }
        }
    }
}

extension FfiSearchFilter {
    /// As the SDK finds the filter that it makes suggestions for.
    fileprivate func holds(_ caret: UInt64) -> Bool {
        keywordRange.start < caret && caret <= valueRange.end
    }

    fileprivate var isAmbiguous: Bool {
        if case .ambiguous = resolved { true } else { false }
    }
}
