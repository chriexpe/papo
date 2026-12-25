//! Whether an account's replies notify the person they answer, unless a reply says otherwise: the
//! account's setting "Mention when replying", as its server has it, and changing it there.

public import Observation
public import PapoFFI

/// The setting of one exact session. Another session gets a fresh one.
@MainActor
@Observable
public final class ReplyDefault {
    /// As the server last said it. On until then, which is what a server starts with.
    public private(set) var notifiesAuthor = true
    /// Whether the server has said it at all.
    public private(set) var isKnown = false
    /// What the person asked for, until the server has answered.
    public private(set) var changingTo: Bool?
    /// Whether the last change did not work, as far as is known.
    public var hasFailed: Bool { failed != nil }

    /// What the server did not take, or may not have taken.
    private var failed: Bool?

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
        isKnown = true
        // It took the change after all, or somebody made it on another device.
        if notifiesAuthor == failed { failed = nil }
    }

    /// Has the server change it, once: what fails is not tried again. Does nothing before the setting
    /// is known, when it is so already, or while an earlier change is on its way.
    public func change(to notifiesAuthor: Bool, by session: FfiSession) async {
        guard isKnown, changingTo == nil, notifiesAuthor != self.notifiesAuthor else { return }
        changingTo = notifiesAuthor
        failed = nil
        defer { changingTo = nil }
        do {
            let result = try await session.operations().changeNotificationSwitch(
                change: .notifyReply(value: notifiesAuthor))
            self.notifiesAuthor = notifiesAuthor
            await session.readAgain(.accountSettings, after: result.refresh)
        } catch {
            failed = notifiesAuthor
        }
    }
}
