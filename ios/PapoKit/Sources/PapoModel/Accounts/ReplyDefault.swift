//! Whether an account's replies notify the person they answer, unless a reply says otherwise: the
//! account's setting "Mention when replying", as its server has it.

public import Observation
public import PapoFFI

/// The setting of one exact session. Another session gets a fresh one.
@MainActor
@Observable
public final class ReplyDefault {
    /// As the server last said it. On until then, which is what a server starts with.
    public private(set) var notifiesAuthor = true

    public init() {}

    /// Follows the setting until the session ends or the task is cancelled.
    public func follow(_ session: FfiSession) async throws {
        let notifications = try session.notifications()
        defer { notifications.release() }
        try await PapoModel.follow(notifications.observeAccountSettings()) { event in
            self.learn(event)
        }
    }

    func learn(_ event: FfiAccountNotificationEvent) {
        // While the server's answer is missing, the last one is the best guess.
        guard case .known(let settings) = event else { return }
        notifiesAuthor = settings.notifyReply
    }
}
