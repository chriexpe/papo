//! What stands in a search field: the filters that are settled, and the words after them. What the
//! words mean is the SDK's to say, which reads it all as one text.

import Foundation
public import PapoFFI

/// A filter that says exactly what it means, such as "from: Lia". It stands apart from the words, as
/// one of Apple's search tokens.
public struct SettledFilter: Hashable, Identifiable, Sendable {
    public enum Value: Hashable, Sendable {
        case person(String)
        case channel(String)
        case date(FfiSearchDate)
        /// A link in the words.
        case link
        /// A file of any kind, such as a picture.
        case file
    }

    public let keyword: FfiSearchKeyword
    public let value: Value

    /// No search has the same filter twice.
    public var id: Self { self }

    /// By its ID, so that it goes on meaning the same whatever people are called. A date is the day
    /// that it was when it was settled: "yesterday" is another one tomorrow.
    fileprivate var raw: String {
        let value =
            switch value {
            case .person(let id), .channel(let id), .date(.day(let id)): id
            case .date(.month(let year, let month)): String(format: "%04d-%02d", year, month)
            case .date(.year(let year)): String(format: "%04d", year)
            case .link: "link"
            case .file: "file"
            }
        return SearchLanguage.english.spelling(of: keyword) + value
    }

    /// Whether a search takes only one of the two.
    fileprivate func rulesOut(_ other: SettledFilter) -> Bool {
        // A message can have more than one thing.
        if keyword == other.keyword { return keyword != .has || value == other.value }
        guard case .date = value, case .date = other.value else { return false }
        return keyword == .during || other.keyword == .during
    }
}

extension SettledFilter.Value {
    /// Nil for what is not clear yet, and for what has no settled form.
    init?(_ value: FfiSearchValue) {
        switch value {
        case .person(let id): self = .person(id)
        case .channel(let id): self = .channel(id)
        case .date(let date): self = .date(date)
        case .link: self = .link
        case .file: self = .file
        case .empty, .ambiguous, .unknown, .unavailable: return nil
        }
    }
}

public struct SearchText: Equatable, Sendable {
    /// In the order in which they were settled.
    public var filters: [SettledFilter]
    public var typed: String
    /// Where the caret is in `typed`, in UTF-16 as UIKit counts. Nil while it is not in there, or
    /// when more than a place is selected.
    public var caret: Int?

    public init(filters: [SettledFilter] = [], typed: String = "", caret: Int? = nil) {
        self.filters = filters
        self.typed = typed
        self.caret = caret
    }

    /// Typed to its end, which is where the caret is taken to be when nothing says where it is.
    public init(filters: [SettledFilter] = [], typing typed: String) {
        self.init(filters: filters, typed: typed, caret: typed.utf16.count)
    }

    public var isEmpty: Bool { filters.isEmpty && typed.allSatisfy(\.isWhitespace) }

    /// As the SDK reads it, which knows only straight quotes. The keyboard writes curly ones, as long
    /// as those, and not every field can keep it from that.
    var raw: String {
        settledRaw + String(typed.map { $0 == "\u{201C}" || $0 == "\u{201D}" ? "\"" : $0 })
    }

    /// Where `typed` begins in `raw`, in UTF-16.
    var typedStart: Int { settledRaw.utf16.count }

    private var settledRaw: String { filters.map { $0.raw + " " }.joined() }

    /// Takes `range` of `typed` out, with the space after it, and puts `filter` among the settled
    /// ones. An earlier filter that cannot stand beside it goes.
    mutating func settle(_ filter: SettledFilter, typedAt range: Range<Int>) {
        let words = NSString(string: typed)
        var taken = NSRange(range)
        let isFollowedBySpace =
            taken.upperBound < words.length
            && words.substring(with: NSRange(location: taken.upperBound, length: 1))
                .allSatisfy(\.isWhitespace)
        if isFollowedBySpace { taken.length += 1 }
        typed = words.replacingCharacters(in: taken, with: "")
        caret = caret.map { caret in
            caret >= taken.upperBound ? caret - taken.length : min(caret, taken.lowerBound)
        }
        filters.removeAll { $0.rulesOut(filter) }
        filters.append(filter)
    }
}
