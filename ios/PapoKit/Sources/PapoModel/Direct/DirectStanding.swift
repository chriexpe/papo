//! Whether one direct conversation is closed to its reader because one of the two blocks the other.
//! That this account blocks the person is in its own list. The other way round only the server knows,
//! and it says so to nobody who does not ask.

public import Observation
import PapoFFI

/// Keep one for as long as the conversation shows, and `follow` meanwhile.
@MainActor
@Observable
public final class DirectStanding {
    /// Why nobody can write.
    public enum Barrier: Equatable, Sendable {
        /// This account blocks the person, or did until just now and the conversation is not back.
        case youBlocked
        /// The server refuses. It does not say who of the two blocks the other.
        case refused
    }

    private var isRefused = false

    private let account: OpenAccount
    private let channelId: String

    public init(of account: OpenAccount, channelId: String) {
        self.account = account
        self.channelId = channelId
    }

    /// Nil as long as nothing is known to be in the way. `person` is whom the conversation is with,
    /// nil for a channel, which nobody can be blocked from in this way.
    public func barrier(with person: String?) -> Barrier? {
        guard let person else { return nil }
        if account.blocks.contains(person) || account.blocks.isEnding(person) {
            return .youBlocked
        }
        return isRefused ? .refused : nil
    }

    /// What decides whether to ask the server.
    private struct Occasion: Equatable {
        let canAsk: Bool
        /// When the latest message came, or nil while the conversation is not listed. A refusal can
        /// be over when it changes: the person writes again.
        let activity: String?
    }

    /// Asks the server now, on every new connection, after every unblock, and after a refusal when
    /// something happens in the conversation, until the task is cancelled. `list` is the one that has
    /// the conversation. There is nothing to ask about a channel.
    public func follow(_ person: String?, in list: DirectList) async {
        guard let person else { return }
        var last: Occasion?
        for await occasion in Observations({ self.occasion(with: person, in: list) }) {
            let isPossibleAgain = last?.canAsk != true
            let mayBeOver = isRefused && last?.activity != occasion.activity
            last = occasion
            if occasion.canAsk, isPossibleAgain || mayBeOver { await ask() }
        }
    }

    private func occasion(with person: String, in list: DirectList) -> Occasion {
        Occasion(
            canAsk: account.facts.connection == .online && !account.blocks.contains(person),
            activity: list[account.id, channelId]?.activityAt)
    }

    /// What was known stays when the server does not answer.
    private func ask() async {
        do {
            _ = try await account.session.operations().directConversation(
                conversationId: channelId)
            isRefused = false
        } catch FfiOperationError.Session(let reason) where reason.isBlocked {
            isRefused = true
        } catch {
            // Another connection asks again.
        }
    }
}
