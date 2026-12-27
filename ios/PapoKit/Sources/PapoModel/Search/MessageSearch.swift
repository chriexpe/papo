//! A search for messages, from one conversation or in a whole server: what stands in its field, what
//! is offered for it, and when that is a question to ask. The SDK reads the text, and `FoundMessages`
//! has the answers. How it looks, and going to what was found, is the screen's.

public import Foundation
public import Observation
public import PapoFFI

/// Keep one for as long as what it is searched from shows, and `follow` meanwhile.
@MainActor
@Observable
public final class MessageSearch {
    public enum Scope: Equatable, Sendable {
        /// Every channel of the server that the account may read.
        case server
        case conversation
    }

    public let found: FoundMessages
    public private(set) var text = SearchText()
    public private(set) var scope = Scope.server
    /// Takes the place of what was found for as long as it is there.
    public private(set) var offer: SearchOffer?

    /// The filter whose day is chosen in a calendar at this moment. The field loses its caret meanwhile,
    /// and with it what is offered.
    public private(set) var dayQuestion: DayQuestion?
    /// Whether the field has something in it that is still being put together, as in Chinese or Japanese.
    /// `text` is without it.
    public var isComposing = false
    /// The filters of the text, settled or not. Nil inside a quote, where all is words.
    private var written: [FfiSearchKeyword]?
    /// How often a filter was begun, each of which needs the keyboard.
    public private(set) var beginnings = 0

    /// The filter that nothing is searched for until it is clear.
    @ObservationIgnored private var open: OpenFilter?
    /// Looks up what `open` can mean. Until then the last offer stays.
    @ObservationIgnored private(set) var lookingUp: Task<Void, Never>?
    /// Whether the person was done writing before that was known.
    @ObservationIgnored private var isSubmitted = false
    /// Nil until `follow` opened it.
    @ObservationIgnored private var surface: FfiSearch?

    private let account: OpenAccount
    /// Nil when it is searched from no conversation, and always in the whole server.
    private let channelId: String?
    private let language: SearchLanguage
    private let timeZone: TimeZone
    private let pause: Duration
    private let now: () -> Date

    /// Searches `pause` after the last change of the text. `now` says which day "yesterday" is.
    public init(
        of account: OpenAccount, channelId: String? = nil, language: SearchLanguage,
        timeZone: TimeZone = .current, pause: Duration = .milliseconds(300),
        now: @escaping () -> Date = { Date() }
    ) {
        self.account = account
        self.channelId = channelId
        self.language = language
        self.timeZone = timeZone
        self.pause = pause
        self.now = now
        found = FoundMessages(session: account.session, timeZone: timeZone)
    }

    /// Whether the rest of the server can be searched from here, which it cannot from a direct
    /// conversation.
    public var reachesServer: Bool {
        channelId == nil || account.channels.channels.contains { $0.id == channelId }
    }

    /// Searches until the session closes or the task is cancelled. Called again, as for a page
    /// that was out of sight and is back, it looks once more for what stands in the field.
    public func follow() async throws {
        let session = account.session
        try await withReleased(
            open: { try session.openSearch() },
            release: { $0.release() },
            body: { surface in
                self.surface = surface
                defer {
                    self.surface = nil
                    lookingUp?.cancel()
                    found.isOnline = false
                    found.leave()
                }
                look(after: nil)
                try await PapoModel.follow(session.observeConnection()) { status in
                    found.isOnline = status.state == .online
                }
            })
    }

    // MARK: Writing

    /// The field has this in it now.
    public func write(_ text: SearchText) {
        guard text != self.text else { return }
        self.text = text
        look(after: pause)
    }

    /// The filters that can still be added once one is settled. Empty while something else is offered,
    /// and where one could not begin, or would take the place of what is being written.
    public var moreFilters: [FfiSearchKeyword] {
        guard offer == nil, !text.filters.isEmpty, !isComposing, let written else { return [] }
        return searchOfferedFilters(scope: place, settled: written)
    }

    /// Writes the beginning of a filter after the words, and its value comes next.
    public func begin(_ keyword: FfiSearchKeyword) {
        let words = text.typed.trimmingCharacters(in: .whitespaces)
        let beginning = language.spelling(of: keyword)
        write(
            SearchText(
                filters: text.filters, typing: words.isEmpty ? beginning : "\(words) \(beginning)"))
        beginnings += 1
    }

    /// Asks for the day of the date filter at the caret. Answer with `choose(day:)` or `leaveDay()`.
    public func askForDay() {
        guard let filter = open?.filter, filter.keyword.isDate else { return }
        dayQuestion = DayQuestion(filter: filter, text: text)
    }

    /// `day` is any moment of it.
    public func choose(day: Date) {
        guard let question = dayQuestion else { return }
        dayQuestion = nil
        // It says where the filter stands in the text that it was asked for.
        guard text.raw == question.text.raw else { return }
        settle(question.filter, as: .date(.day(day: day.written(in: timeZone))))
        look(after: nil)
    }

    public func leaveDay() { dayQuestion = nil }

    public func choose(_ choice: SearchOffer.Choice) {
        // The last offer stays for a moment, and may be for a filter of another kind.
        guard let open, offer?.keyword == open.filter.keyword else { return }
        settle(open.filter, as: choice.value)
        look(after: nil)
    }

    /// The person is done writing. What is offered first for the filter at the caret is taken, unless
    /// that says already what it means.
    public func submit() {
        if let open, open.isAtCaret {
            if let value = SettledFilter.Value(open.filter.resolved) {
                settle(open.filter, as: value)
            } else if lookingUp != nil {
                isSubmitted = true
                return
            } else if case .values(let choices, _) = offer, let first = choices.first {
                settle(open.filter, as: first.value)
            }
        }
        look(after: nil)
    }

    public func look(in scope: Scope) {
        guard scope != self.scope else { return }
        self.scope = scope
        // It would look elsewhere all the same.
        if scope == .conversation { text.filters.removeAll { $0.keyword == .in } }
        look(after: nil)
    }

    /// Leaves the words.
    public func clearFilters() {
        text.filters = []
        look(after: nil)
    }

    /// Only what is typed is ever open or finished, never what is settled.
    private func settle(_ filter: FfiSearchFilter, as value: SettledFilter.Value) {
        let start = Int(filter.keywordRange.start) - text.typedStart
        let end = Int(filter.valueRange.end) - text.typedStart
        text.settle(SettledFilter(keyword: filter.keyword, value: value), typedAt: start..<end)
        if filter.keyword == .in { scope = .server }
    }

    // MARK: Reading

    /// Looks at the text again: offers something for it, or searches for it after `pause`.
    private func look(after pause: Duration?) {
        guard let surface, let draft = settled(on: surface) else { return }
        let last = lookingUp
        last?.cancel()
        lookingUp = nil
        isSubmitted = false
        open = OpenFilter(in: text, read: draft)
        let view = draft.snapshot()
        written = view.problem == .unclosedQuote ? nil : view.filters.map(\.keyword)
        if channelId == nil, text.asksForNamesOnly {
            offer = nil
            found.forget()
        } else if text.isEmpty {
            offer = .filters(searchOfferedFilters(scope: place, settled: []))
            found.forget()
        } else if let open {
            found.abandon()
            lookingUp = Task {
                // One at a time. On a large server the SDK takes long to find nobody.
                await last?.value
                guard !Task.isCancelled else { return }
                let offer = try? await runBlocking { open.offer(from: draft) }
                guard !Task.isCancelled else { return }
                lookingUp = nil
                self.offer = offer
                if isSubmitted {
                    submit()
                } else if offer == nil {
                    search(for: draft, on: surface, after: pause)
                }
            }
        } else {
            offer = nil
            search(for: draft, on: surface, after: pause)
        }
    }

    private func search(
        for draft: FfiSearchDraft, on surface: FfiSearch, after pause: Duration?
    ) {
        let view = draft.snapshot()
        switch view.problem {
        case nil:
            found.ask(
                FoundMessages.Question(
                    raw: text.raw.trimmingCharacters(in: .whitespacesAndNewlines), scope: place,
                    draft: draft, surface: surface),
                after: pause)
        case .empty:
            found.forget()
        case .unclosedQuote:
            found.abandon()
        case .unresolved(let index) where view.filters[Int(index)].isUnfinished:
            found.abandon()
        case .unresolved, .repeated, .tooLong, .noDays:
            found.findNothing()
        }
    }

    /// Reads the text, with each filter that is finished settled.
    private func settled(on surface: FfiSearch) -> FfiSearchDraft? {
        while true {
            guard
                let draft = try? surface.read(
                    raw: text.raw, scope: place,
                    calendar: language.calendar(at: now(), in: timeZone))
            else { return nil }
            let finished = draft.snapshot().filters.lazy.compactMap { filter in
                self.text.finishes(filter)
                    ? SettledFilter.Value(filter.resolved).map { (filter, $0) } : nil
            }.first
            guard let (filter, value) = finished else { return draft }
            settle(filter, as: value)
        }
    }

    private var place: FfiSearchScope {
        guard let channelId else { return .server }
        guard reachesServer else { return .direct(channelId: channelId) }
        return scope == .server ? .server : .channel(channelId: channelId)
    }
}

extension SearchText {
    /// Whether more was typed after this filter, and the caret is not in it.
    fileprivate func finishes(_ filter: FfiSearchFilter) -> Bool {
        let end = Int(filter.valueRange.end)
        guard filter.keywordRange.start >= typedStart, end < raw.utf16.count else { return false }
        return caret.map { typedStart + $0 > end } ?? true
    }
}

extension FfiSearchFilter {
    /// Whether its value is still to come or to be chosen, as opposed to one that means nothing.
    fileprivate var isUnfinished: Bool {
        switch resolved {
        case .empty, .ambiguous: true
        default: false
        }
    }
}
