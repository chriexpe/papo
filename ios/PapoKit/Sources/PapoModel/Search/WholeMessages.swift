//! Looks for all of the messages that a search found, of which the server tells only the words. The SDK
//! finds one by reading its conversation from the newest message back, so only what is on the screen
//! is looked for, a few pages at a time and not for ever. The messages are `FoundMessages`' to keep.

import PapoFFI

@MainActor
final class WholeMessages {
    /// Hears of each message once: all of it, or nil when it was given up.
    var tell: ((_ messageId: String, _ message: FfiMessage?) -> Void)?
    /// Hears that the hits lead nowhere any more, because the connection that they came by is gone.
    /// They wait for `look` with the hits of another answer.
    var cutOff: (() -> Void)?

    private let session: FfiSession
    /// The connection that the hits came by.
    private var connection: UInt64?
    /// The hits that nobody heard of yet.
    private var missing: [Missing] = []
    /// By the message's ID, how many views show a hit. Two do for a moment when one layout of the
    /// results takes the place of another.
    private var views: [String: Int] = [:]

    /// As many as the SDK reads at once for one account.
    private static let mostAtOnce = 2
    /// The SDK reads four pages in a turn, of a hundred messages each.
    private static let mostTurns = 5

    private final class Missing {
        let id: String
        /// Goes on where it stopped with each turn. Nil when nothing can lead to the message.
        let request: FfiDetachedMessageRequest?
        var turns = 0
        var isBeingRead = false

        init(_ hit: SearchHit, on surface: FfiSearch) {
            id = hit.id
            request = try? surface.hydrate(hit: hit.source)
        }
    }

    init(_ session: FfiSession) {
        self.session = session
    }

    /// `surface` is the one that found them, over `connection`.
    func look(for hits: [SearchHit], on surface: FfiSearch, over connection: UInt64) {
        self.connection = connection
        missing += hits.map { Missing($0, on: surface) }
        goOn()
    }

    /// Forgets the hits. What is on the screen stays known: another search may find the same again,
    /// whose views then stay.
    func stop() {
        for hit in missing { hit.request?.cancel() }
        missing = []
    }

    func appeared(_ messageId: String) {
        views[messageId, default: 0] += 1
        goOn()
    }

    func disappeared(_ messageId: String) {
        guard let count = views[messageId] else { return }
        views[messageId] = count > 1 ? count - 1 : nil
    }

    private func goOn() {
        guard nextToRead != nil else { return }
        guard session.generation() == connection else {
            cutOff?()
            return
        }
        while missing.count(where: \.isBeingRead) < Self.mostAtOnce, let next = nextToRead {
            next.isBeingRead = true
            Task { await read(next) }
        }
    }

    /// The ones that were looked for least go first, or one far back would hold up all the others.
    private var nextToRead: Missing? {
        missing.lazy.filter { !$0.isBeingRead && self.views[$0.id] != nil }
            .min { $0.turns < $1.turns }
    }

    private func read(_ hit: Missing) async {
        let update: FfiDetachedMessageUpdate?
        do {
            update = try await hit.request?.nextBatch()
        } catch {
            // Another turn begins at the same place.
            update = .pending
        }
        // Not after it was forgotten.
        guard missing.contains(where: { $0 === hit }) else { return }
        hit.isBeingRead = false
        // It says nothing of the message that its connection was lost.
        if session.generation() == connection {
            hit.turns += 1
            switch update {
            case .ready(let message): settle(hit, as: message)
            case .pending where hit.turns < Self.mostTurns: break
            case .pending, .unavailable, nil: settle(hit, as: nil)
            }
        }
        goOn()
    }

    private func settle(_ hit: Missing, as message: FfiMessage?) {
        missing.removeAll { $0 === hit }
        tell?(hit.id, message)
    }
}
