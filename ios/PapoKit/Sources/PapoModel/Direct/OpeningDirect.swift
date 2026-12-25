//! Opening the direct conversation with someone. The server opens it or brings back one that was
//! closed; it can show once the list has it.

import Observation
public import PapoFFI

public enum OpeningDirectFailure: Error {
    /// One of the two blocked the other.
    case refused
    case failed
}

extension DirectList {
    /// Gives the ID of the conversation once it is listed. One that is listed already needs no
    /// connection.
    ///
    /// Throws `CancellationError` when the task is cancelled, and `OpeningDirectFailure` otherwise.
    public func open(
        with userId: String, from session: FfiSession, within limit: Duration = .seconds(10)
    ) async throws -> String {
        let account = session.account()
        let known = conversations.first { $0.userId == userId && $0.account == account }
        if let known { return known.channelId }
        return try await reopen(with: userId, from: session, within: limit)
    }

    /// Like `open`, but asks the server also when the conversation is listed. The server can have
    /// hidden it since.
    func reopen(
        with userId: String, from session: FfiSession, within limit: Duration
    ) async throws -> String {
        let account = session.account()
        let channelId = try await Self.request(userId, from: session)
        try Task.checkCancellation()
        guard await isListed(channelId, of: account, within: limit) else {
            try Task.checkCancellation()
            throw OpeningDirectFailure.failed
        }
        return channelId
    }

    private static func request(
        _ userId: String, from session: FfiSession
    ) async throws(OpeningDirectFailure) -> String {
        do {
            let result = try await session.operations().openDirectConversation(userId: userId)
            guard case .direct(let conversation) = result.value else { throw FfiError.Unsupported }
            await session.readAgain(.social, after: result.refresh)
            return conversation.id
        } catch FfiOperationError.Session(let reason) where reason.isBlocked {
            throw .refused
        } catch {
            throw .failed
        }
    }

    /// Whether the conversation came into the list in time.
    private func isListed(
        _ channelId: String, of account: FfiAccountId, within limit: Duration
    ) async -> Bool {
        let watching = Task {
            for await isListed in Observations({ self[account, channelId] != nil })
            where isListed { return true }
            return false
        }
        let givingUp = Task {
            try? await Task.sleep(for: limit)
            watching.cancel()
        }
        defer { givingUp.cancel() }
        return await withTaskCancellationHandler {
            await watching.value
        } onCancel: {
            watching.cancel()
        }
    }
}

extension FfiError {
    /// Whether the server refused because one of the two blocks the other.
    var isBlocked: Bool {
        if case .Request(.problem(_, .directMessageBlocked)) = self { true } else { false }
    }
}
