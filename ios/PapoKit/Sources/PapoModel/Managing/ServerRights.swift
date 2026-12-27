//! Which pages of the server's settings an account may open. The server decides again on every change.

public import Observation
public import PapoFFI

/// One page of what can be changed about a server.
public enum ManagingPage: CaseIterable, Sendable {
    case general, channels, roles, people, emoji, webhooks, auditLog

    func isAllowed(by rights: FfiServerCapabilities) -> Bool {
        switch self {
        case .general, .emoji, .auditLog: rights.manageServer
        case .channels: rights.manageChannels
        case .roles: rights.manageRoles
        case .people: rights.banNonowner
        case .webhooks: rights.manageWebhooks
        }
    }
}

/// The rights of one exact session.
@MainActor
@Observable
public final class ServerRights {
    /// In the order in which they are listed. Without a connection those of before, so that a page
    /// stays open while it comes back.
    public private(set) var pages: [ManagingPage] = []

    /// Whether the server has said what the account may do. Until then no pages mean nothing.
    private var isKnown = false

    init() {}

    /// Whether the account certainly may not open the page, or none at all for nil.
    public func forbids(_ page: ManagingPage?) -> Bool {
        let isAllowed = page.map(pages.contains) ?? !pages.isEmpty
        return isKnown && !isAllowed
    }

    /// Follows the session until it ends or the task is cancelled.
    func follow(_ session: FfiSession) async throws {
        let rights = session.observeAccountCapabilities()
        update(rights.snapshot().server)
        try await PapoModel.follow(rights) { self.update($0.server) }
    }

    private func update(_ state: FfiServerCapabilitiesState) {
        guard case .available(let rights) = state else { return }
        let pages = ManagingPage.allCases.filter { $0.isAllowed(by: rights) }
        if self.pages != pages { self.pages = pages }
        if !isKnown { isKnown = true }
    }
}
