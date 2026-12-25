//! The pinned messages of one conversation, and pinning one or taking its pin away. The server keeps
//! them. The SDK knows them only for as long as one connection lasts, and hears of a new one only
//! when it holds the message already, so they are asked for on every connection and whenever they
//! are shown. Who may pin is `MessageAllowances`' to say.

public import Observation
public import PapoFFI

/// Keep one for as long as the conversation shows, and `follow` meanwhile.
@MainActor
@Observable
public final class PinnedMessages {
    /// Whether the server could not be asked while they are not known. `refresh` asks again.
    public private(set) var hasFailed = false

    /// Nil while they are not known.
    private var pinned: [Pin]?
    /// The messages whose pin is being changed.
    private var changing: Set<String> = []

    private struct Pin {
        let id: String
        let message: FfiMessage
    }

    private let account: OpenAccount
    private let channelId: String
    /// Nil until `follow` opened it.
    @ObservationIgnored private var list: FfiPins?

    public init(of account: OpenAccount, channelId: String) {
        self.account = account
        self.channelId = channelId
    }

    /// The one that was pinned last comes first. Nil while they are not known. Reads every text
    /// anew, so ask once for each time they are drawn.
    public var messages: [MessageRow]? {
        pinned?.map { pin in
            let text = account.emojis.parse(pin.message.snapshot().content ?? "")
            return MessageRow(
                id: pin.id, message: pin.message, content: text, reply: nil, pending: nil,
                userId: account.id.userId, attention: nil)
        }
    }

    /// Whether this message is pinned. Nil while that is not known or about to change, when it can be
    /// neither pinned nor unpinned.
    public func holds(_ messageId: String) -> Bool? {
        guard !changing.contains(messageId) else { return nil }
        return pinned.map { $0.contains { $0.id == messageId } }
    }

    /// Follows them until the conversation closes or the task is cancelled. Nothing is known of them
    /// after that.
    public func follow() async throws {
        let session = account.session
        try await withReleased(
            open: {
                try await session.whenAllowed(channelId: channelId) {
                    try await session.openPins(channelId: self.channelId)
                }
            },
            release: { $0.release() },
            body: { list in
                self.list = list
                defer {
                    self.list = nil
                    pinned = nil
                }
                let changes = try await list.subscribe()
                await take(changes.snapshot())
                try await PapoModel.follow(changes) { change in
                    // After the other event nothing follows.
                    if case .update(let state) = change { await take(state) }
                }
            })
    }

    /// Asks the server for them. What was known stays when it does not answer.
    public func refresh() async {
        guard let list else { return }
        hasFailed = false
        do {
            try await list.refresh()
            try await show(list)
        } catch {
            // Told below, where nothing is known.
        }
        // Without a connection it asked nobody, which is no failure to the SDK.
        hasFailed = pinned == nil
    }

    /// Pins this message, or takes its pin away. Gives false, and asks nobody, when it is so already
    /// or while an earlier change of it is on its way. Throws when the server did not take it, or did
    /// not answer.
    @discardableResult
    public func setPinned(_ isPinned: Bool, _ messageId: String) async throws -> Bool {
        let isSoAlready = pinned?.contains { $0.id == messageId } == isPinned
        guard !isSoAlready, changing.insert(messageId).inserted else { return false }
        defer { changing.remove(messageId) }
        let operations = account.session.operations()
        if isPinned {
            _ = try await operations.pinMessage(channelId: channelId, messageId: messageId)
        } else {
            _ = try await operations.unpinMessage(channelId: channelId, messageId: messageId)
        }
        // The SDK read them again already. Otherwise the old state would be back for a moment.
        if let list { try? await show(list) }
        return true
    }

    private func take(_ state: FfiPinsState) async {
        show(state)
        if pinned == nil { await refresh() }
    }

    /// Shows what the SDK knows now.
    private func show(_ list: FfiPins) async throws {
        let now = try await list.subscribe()
        defer { now.cancel() }
        show(now.snapshot())
    }

    private func show(_ state: FfiPinsState) {
        guard case .known(let messages) = state else {
            pinned = nil
            return
        }
        pinned = messages.compactMap { message in
            message.snapshot().id.map { Pin(id: $0, message: message) }
        }
        hasFailed = false
    }
}

extension FfiPinsSubscription: SdkSubscription {}
