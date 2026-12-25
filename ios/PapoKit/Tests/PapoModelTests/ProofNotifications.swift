//! The notifications that a test's server has for its account.

import PapoFFI

extension FfiProofNotification {
    /// "Number 1" is of one minute after midnight in Greenwich, on 1 January 2026.
    static func number(
        _ minute: Int, in channelId: String, member: UInt32? = 1, mentionsAccount: Bool = false,
        isRead: Bool = false
    ) -> FfiProofNotification {
        FfiProofNotification(
            channelId: channelId, member: member, mentionsAccount: mentionsAccount,
            content: "Number \(minute)", isRead: isRead,
            createdAtUs: (1_767_225_600 + Int64(minute) * 60) * 1_000_000)
    }
}

extension FfiProductionProof {
    /// One in each of these minutes, all in the first channel and unread.
    @MainActor
    func setNotifications(server: FfiProofServer, minutes: ClosedRange<Int>) async throws {
        let channel = channelIds(server: server)[0]
        try await setNotifications(
            server: server, notifications: minutes.map { .number($0, in: channel) })
    }
}
