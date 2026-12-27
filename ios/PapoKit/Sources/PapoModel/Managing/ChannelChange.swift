//! One thing that somebody changes about the channels of a server.

public import PapoFFI

public enum ChannelChange: Sendable {
    case creation(NewChannel)
    case name(String, channel: String)
    /// Without words the channel has none.
    case topic(String, channel: String)
    case place(ChannelMove)
    /// The role gets in from then on. A channel that lists no role is open, so the first one closes
    /// it to everyone else.
    case newRole(String, channel: String)
    case right(ChannelRight, Bool, role: String, channel: String)
    /// The channel lists the role no longer. Without the last one it is open again.
    case roleRemoval(String, channel: String)
    /// A category leaves its channels behind, without a category.
    case deletion(channel: String)

    /// What it changes.
    public enum Part: Hashable, Sendable {
        case newChannel, newCategory
        case name(channel: String)
        case topic(channel: String)
        case place(channel: String)
        case newRole(channel: String)
        case right(ChannelRight, role: String, channel: String)
        case roleRemoval(String, channel: String)
        case deletion(channel: String)
    }

    public var part: Part {
        switch self {
        case .creation(let new): new.kind == .category ? .newCategory : .newChannel
        case .name(_, let channel): .name(channel: channel)
        case .topic(_, let channel): .topic(channel: channel)
        case .place(let move): .place(channel: move.channelId)
        case .newRole(_, let channel): .newRole(channel: channel)
        case .right(let right, _, let role, let channel):
            .right(right, role: role, channel: channel)
        case .roleRemoval(let role, let channel): .roleRemoval(role, channel: channel)
        case .deletion(let channel): .deletion(channel: channel)
        }
    }
}

/// A channel or category that is to be made. The server puts it behind all others.
public struct NewChannel: Sendable {
    public let name: String
    public let kind: FfiChannelKind
    /// The category that it goes into. A category has none.
    public let categoryId: String?

    public init(name: String, kind: FfiChannelKind, categoryId: String? = nil) {
        (self.name, self.kind, self.categoryId) = (name, kind, categoryId)
    }
}

/// Why the server never takes a change, however often it is asked.
public enum ChannelRefusal: Sendable {
    /// Another channel or category is called so.
    case nameTaken
    /// The server has as many channels as it can have.
    case tooMany
    /// It cannot stand there.
    case noSuchPlace

    /// Nil for a failure of `change` that another try may not meet.
    public init?(_ failure: any Error, of change: ChannelChange) {
        switch failure {
        case FfiOperationError.Session(.Request(.problem(status: 400, _))):
            // The next try would ask for the same place.
            guard case .place = change else { return nil }
            self = .noSuchPlace
        case FfiOperationError.Session(.Request(.problem(_, .channelNameTaken))): self = .nameTaken
        case FfiOperationError.Session(.Request(.problem(_, .channelLimitReached))): self = .tooMany
        default: return nil
        }
    }
}

extension [FfiChannelItem] {
    /// As the list will be once the server took the change, for what shows before that: the order, and
    /// who may do what. Unchanged for everything else.
    func anticipating(_ change: ChannelChange) -> [FfiChannelItem] {
        switch change {
        case .place(let move):
            return moving(move)
        case .newRole(let role, let channel):
            return changing(channel) { item in
                guard !item.access.contains(where: { $0.roleId == role }) else { return }
                item.access.append(FfiChannelRoleAccess(newRole: role))
            }
        case .right(let right, let isGranted, let role, let channel):
            return changing(channel) { item in
                guard let index = item.access.firstIndex(where: { $0.roleId == role }) else {
                    return
                }
                item.access[index][right] = isGranted
            }
        case .creation, .name, .topic, .roleRemoval, .deletion:
            return self
        }
    }

    private func changing(_ id: String, _ change: (inout FfiChannelItem) -> Void) -> Self {
        guard let index = firstIndex(where: { $0.id == id }) else { return self }
        var changed = self
        change(&changed[index])
        return changed
    }
}
