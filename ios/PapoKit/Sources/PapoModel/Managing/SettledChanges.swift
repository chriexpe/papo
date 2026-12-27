//! Whether something that a server was asked to change is so by now. It may have taken what it did not
//! answer, and then there is nothing left to say about it.

import PapoFFI

extension ServerChange {
    /// False when it cannot be told.
    @MainActor
    public func isSettled(for account: OpenAccount) -> Bool {
        switch self {
        case .name(let name): account.facts.server?.name == name
        case .open: account.facts.server?.public == true
        case .picture, .closed: false
        }
    }
}

extension ChannelChange {
    /// False when it cannot be told.
    @MainActor
    public func isSettled(for account: OpenAccount) -> Bool {
        let channels = account.channels.channels
        func channel(_ id: String) -> FfiChannelItem? { channels.first { $0.id == id } }
        func access(_ role: String, in id: String) -> FfiChannelRoleAccess? {
            channel(id)?.access.first { $0.roleId == role }
        }
        switch self {
        case .creation(let new):
            return channels.contains { $0.kind == new.kind && $0.name == new.name }
        case .name(let name, let id):
            return channel(id)?.name == name
        case .topic(let topic, let id):
            return channel(id).map { ($0.topic ?? "") == topic } ?? false
        case .place(let move):
            // There is nothing to ask for when it stands there already.
            let request = Result {
                try administrationChannelMove(
                    channels: channels, channelId: move.channelId, parentId: move.categoryId,
                    neighbour: move.neighbour)
            }
            if case .success(nil) = request { return true }
            return false
        case .newRole(let role, let id):
            return access(role, in: id) != nil
        case .right(let right, let isGranted, let role, let id):
            return access(role, in: id).map { $0[right] == isGranted } ?? false
        case .roleRemoval(let role, let id):
            return channel(id) != nil && access(role, in: id) == nil
        case .deletion(let id):
            return account.channelManagement.isGone(id)
        }
    }
}

extension RoleChange {
    /// False when it cannot be told.
    @MainActor
    public func isSettled(for account: OpenAccount) -> Bool {
        switch self {
        case .create(let name):
            account.roles.all.contains { $0.label.name == name }
        case .name(let id, _), .colour(let id, _), .permission(let id, _, _):
            account.roles[id].map { applied(to: $0) == $0 } ?? false
        case .delete(let id):
            account.roles.isGone(id)
        case .give(let id, let person):
            account.people[person]?.roles.contains { $0.id == id } == true
        case .take(let id, let person):
            account.people[person]?.roles.contains { $0.id == id } == false
        }
    }
}

extension BanChange {
    /// False when it cannot be told.
    @MainActor
    public func isSettled(for account: OpenAccount) -> Bool {
        account.people[person].map { ($0.banned == true) == isBanned } ?? false
    }
}

extension EmojiChange {
    /// False when it cannot be told.
    @MainActor
    public func isSettled(for account: OpenAccount) -> Bool {
        switch self {
        case .add(_, _, let name): account.emojis.all.contains { $0.name == name }
        case .delete(let id, _): !account.emojis.all.contains { $0.id == id }
        }
    }
}

extension WebhookChange {
    /// False when it cannot be told.
    @MainActor
    public func isSettled(for account: OpenAccount) -> Bool {
        switch step {
        case .name(let name):
            account.webhooks[webhookId].map { ($0.displayName ?? "") == name } ?? false
        case .revoke: account.webhooks.isGone(webhookId)
        case .picture, .noPicture: false
        }
    }
}
