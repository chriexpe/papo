//! The search over all places, reached from any of them: one text that finds names at once and, a
//! moment later, messages. Messages are those of the server that Chats shows, because the server
//! searches no direct conversations but one at a time. Where its field is and how a result opens is
//! the screen's.

public import Foundation
public import Observation
public import PapoFFI

/// Keep one for as long as the app runs, and `follow` meanwhile.
@MainActor
@Observable
public final class PlaceSearch {
    public let names = FoundNames()
    /// The search for messages, which has the text. Nil while the server that Chats shows has no
    /// account that is signed in.
    public private(set) var messages: MessageSearch?
    /// Whose server that is.
    public private(set) var account: OpenAccount?

    /// What stands in the field while there is no search for messages.
    private var waiting = SearchText()
    /// Whether the person sees the search, and not something that was found.
    public private(set) var isShowing = false

    private let accounts: Accounts
    private let open: OpenAccounts
    private let direct: DirectList
    private let shown: ShownServer
    /// For the messages of this account.
    private let searching: (OpenAccount) -> MessageSearch

    /// `timeZone`, `pause` and `now` are those of `MessageSearch`.
    public init(
        accounts: Accounts, open: OpenAccounts, direct: DirectList, shown: ShownServer,
        language: SearchLanguage, timeZone: TimeZone = .current,
        pause: Duration = .milliseconds(300), now: @escaping () -> Date = { Date() }
    ) {
        self.accounts = accounts
        self.open = open
        self.direct = direct
        self.shown = shown
        searching = { account in
            MessageSearch(
                of: account, language: language, timeZone: timeZone, pause: pause, now: now)
        }
    }

    /// Searches until the task is cancelled, also while something that was found is looked at: its
    /// messages and how far they were read are the same on the way back.
    public func follow() async {
        async let names: Void = names.follow { self.lookup }
        await followMessages()
        await names
    }

    // MARK: Writing

    public var text: SearchText { messages?.text ?? waiting }

    /// What the field is to have in it. iOS empties the field when it puts the search away, so it has
    /// nothing meanwhile, and on the way back it is given the text like a new one.
    public var fieldText: SearchText { isShowing ? text : SearchText() }

    /// The field has this in it now. Not counted while the search does not show: nobody asked for the
    /// emptying who only looks at a result.
    public func write(_ text: SearchText) {
        guard isShowing else { return }
        set(text)
    }

    private func set(_ text: SearchText) {
        if let messages { messages.write(text) } else { waiting = text }
    }

    // MARK: Coming and going

    public func show() { isShowing = true }

    /// Something that was found shows instead. The text stays for the way back.
    public func leaveForResult() { isShowing = false }

    /// The person is done with it.
    public func close() {
        isShowing = false
        set(SearchText())
    }

    // MARK: Finding

    /// Whether the text is one for which no names are looked for, as one with a filter is.
    public var isOnlyForMessages: Bool { !text.isEmpty && NameQuestion(text) == nil }

    /// Whether nothing has the name that is written, and no message the word. Of a text that is only
    /// for messages `messages` can tell more, if there is one.
    public var findsNothing: Bool {
        guard let question = NameQuestion(text) else { return messages == nil && !text.isEmpty }
        guard names.answered == question, names.isEmpty else { return false }
        guard let messages, !text.asksForNamesOnly else { return true }
        return messages.found.content == .noMatches
    }

    private var lookup: FoundNames.Lookup? {
        guard let question = NameQuestion(text) else { return nil }
        let everyone = open.inOrder(of: accounts)
        return FoundNames.Lookup(
            question: question, shown: account?.session,
            channels: account?.channels.channels ?? [], members: account?.people.members ?? [],
            others: everyone.filter { $0 !== account }.map(\.session),
            conversations: direct.conversations, blocked: everyone.map(\.blocks.all))
    }

    private var shownAccount: OpenAccount? {
        shown.account.flatMap { open[$0.id] }
    }

    private func followMessages() async {
        var following: Task<Void, Never>?
        for await account in Observations({ self.shownAccount }) where account !== self.account {
            following?.cancel()
            await following?.value
            search(account)
            guard let account, let messages else { continue }
            following = Task { await account.keepFollowing { try await messages.follow() } }
        }
        following?.cancel()
        await following?.value
    }

    /// Goes on with the words. The filters go: they mean people and channels of the last server.
    private func search(_ account: OpenAccount?) {
        waiting = SearchText(typing: text.typed)
        self.account = account
        messages = account.map(searching)
        messages?.write(waiting)
    }
}
