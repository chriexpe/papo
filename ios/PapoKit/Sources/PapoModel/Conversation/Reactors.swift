//! Who reacted to a message, for one of its emoji at a time. The server tells in pages, with every
//! emoji in the order people reacted; how that becomes one list, and whether another page is needed,
//! is the SDK's to say.

import Observation
public import PapoFFI

/// Keep one for as long as the list shows, and `load` it whenever `MessageRow.reactions` change.
@MainActor
@Observable
public final class Reactors {
    /// Whose people show.
    public private(set) var emoji: FfiReactionEmoji
    /// This account first, then the others in the order they reacted with `emoji`.
    public private(set) var people: [FfiReactor] = []
    /// Whether more reacted with `emoji` than are here. `loadMore` reads on.
    public private(set) var hasMore = false
    public private(set) var isLoading = false
    /// Whether the server did not answer. `retry` asks again.
    public private(set) var hasFailed = false

    @ObservationIgnored private let account: OpenAccount
    @ObservationIgnored private var row: MessageRow?
    @ObservationIgnored private var pages: Pages?
    /// Counts the calls of `load`. What an earlier one still brings is not used.
    @ObservationIgnored private var turn = 0
    /// People who were asked for already, whether or not the server knows them.
    @ObservationIgnored private var asked: Set<String> = []

    /// The people of one state of a message's reactions, as far as they were read.
    private struct Pages {
        let list: FfiReactors
        let channelId: String
        let messageId: String
        var next: FfiReactorCursor?
    }

    public init(of account: OpenAccount, emoji: FfiReactionEmoji) {
        self.account = account
        self.emoji = emoji
    }

    /// Starts anew with the reactions that the message has now. The people who show stay until the
    /// new ones are here. When nobody reacted with `emoji` any more, it is another one afterwards.
    public func load(_ row: MessageRow) async {
        guard let message = row.message, let channelId = message.snapshot().channelId
        else { return }
        self.row = row
        turn += 1
        let session = account.session
        await read(turn) {
            let shown = try await session.messagePresentation(message: message, pinned: nil)
            let list = try session.openReactors(message: message, chips: shown.reactions)
            let pages = Pages(list: list, channelId: channelId, messageId: row.id)
            return (pages, shown.reactions.map(\.emoji))
        }
    }

    public func loadMore() async {
        guard !isLoading, let pages else { return }
        await read(turn) { (pages, []) }
    }

    /// Starts anew after a failure: what was read before it may belong to an old connection.
    public func retry() async {
        if let row { await load(row) }
    }

    /// Shows the people of another emoji, and reads on until there are some.
    public func choose(_ emoji: FfiReactionEmoji) async {
        self.emoji = emoji
        guard let pages else { return }
        do {
            try show(pages)
        } catch {
            // The connection that the pages came from was replaced.
            return await retry()
        }
        if people.isEmpty, hasMore { await loadMore() }
    }

    /// Reads one page, and further ones for as long as none of them names anyone to show.
    private func read(
        _ turn: Int, _ open: () async throws -> (Pages, offered: [FfiReactionEmoji])
    ) async {
        isLoading = true
        hasFailed = false
        defer { if turn == self.turn { isLoading = false } }
        do {
            var (pages, offered) = try await open()
            repeat {
                let page = try await page(after: pages)
                guard turn == self.turn else { return }
                try pages.list.push(page: page)
                pages.next = page.snapshot().next
                if let first = offered.first, !offered.contains(emoji) { emoji = first }
                try show(pages)
                self.pages = pages
                nameStrangers()
            } while people.isEmpty && hasMore
        } catch {
            if turn == self.turn { hasFailed = true }
        }
    }

    private func page(after pages: Pages) async throws -> FfiReactorPage {
        let answer = try await account.session.operations().reactionUsers(
            channelId: pages.channelId, messageId: pages.messageId, order: .ascending,
            cursor: pages.next)
        guard case .reactors(let page) = answer.value else { throw FfiError.Unsupported }
        return page
    }

    private func show(_ pages: Pages) throws {
        let view = try pages.list.snapshot(filter: emoji)
        if people != view.rows { people = view.rows }
        hasMore = view.wantsMore
    }

    /// `People` has the names of those whom the SDK came across, which these need not be.
    private func nameStrangers() {
        let strangers = people.map(\.userId).filter {
            account.people[$0] == nil && !asked.contains($0)
        }
        guard !strangers.isEmpty else { return }
        asked.formUnion(strangers)
        let session = account.session
        Task { _ = try? await session.loadProfiles(userIds: strangers) }
    }
}
