//! What an account changes about the channels of its server, and the channels as they are to be while the
//! server has not answered.

public import Observation
public import PapoFFI

/// The changes of one exact session. Another session gets fresh ones. The server gets them one after the
/// other: each starts from what the one before left, so that none undoes another.
@MainActor
@Observable
public final class ChannelManagement {
    /// Those that the server has not taken, or that `list` does not have yet, the oldest first.
    private var pending: [PendingChange] = []
    private let list: ChannelList
    private let session: FfiSession
    /// The last change on its way.
    @ObservationIgnored private var last: Task<Void, any Error>?
    /// How many there were.
    @ObservationIgnored private var count = 0

    init(_ session: FfiSession, list: ChannelList) {
        (self.session, self.list) = (session, list)
    }

    /// The server's channels in the order that was asked for last, with the rights that were given last.
    public var channels: [FfiChannelItem] {
        pending.reduce(list.channels) { $0.anticipating($1.change) }
    }

    /// The channel or category, unless the server has it no more, or the SDK not yet.
    public subscript(id: String) -> FfiChannelItem? { channels.first { $0.id == id } }

    /// Whether the server certainly has no such channel any more.
    public func isGone(_ id: String) -> Bool { list.isLoaded && self[id] == nil }

    /// Whether a change of this part is on its way.
    public func isChanging(_ part: ChannelChange.Part) -> Bool {
        pending.contains { $0.change.part == part }
    }

    /// Has the server take the change after those that were asked for before, and the SDK read what
    /// became of it. Throws when the server did not take it or did not answer, or when what it is about
    /// is gone; nothing is sent twice. Deleting a channel that is gone already is no failure.
    public func carryOut(_ change: ChannelChange) async throws {
        count += 1
        let own = count
        pending.append(PendingChange(id: own, change: change))
        let earlier = last
        let task = Task {
            // What became of that one is said there.
            _ = await earlier?.result
            try await finish(own, change)
        }
        last = task
        try await task.value
    }

    /// Lets go of what the server took once the list has it.
    func follow() async {
        for await _ in Observations({ self.list.channels }) { settle() }
    }

    private func finish(_ id: Int, _ change: ChannelChange) async throws {
        do {
            if let refresh = try await send(change) {
                await session.readAgain(.channels, after: refresh)
            }
            answered(id)
        } catch let refusal as FfiOperationError where change.isDone(by: refusal) {
            _ = try? await session.operations().refreshMetadata(scope: .channels)
            answered(id)
        } catch FfiOperationError.Unknown(let reason) {
            // It may have been taken, which the server tells.
            _ = try? await session.operations().refreshMetadata(scope: .channels)
            answered(id)
            throw FfiOperationError.Unknown(reason: reason)
        } catch {
            pending.removeAll { $0.id == id }
            throw error
        }
    }

    private func answered(_ id: Int) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        pending[index].isAnswered = true
        settle()
    }

    private func settle() {
        guard pending.contains(where: \.isAnswered) else { return }
        guard list.channels.map(ChannelFacts.init) == current.map(ChannelFacts.init) else { return }
        pending.removeAll(where: \.isAnswered)
    }

    /// As the SDK has them now, which the list may still be about to hear of.
    private var current: [FfiChannelItem] {
        let channels = session.observeChannels()
        defer { channels.cancel() }
        return channels.snapshot().items
    }

    /// Nil when there was nothing to ask of the server.
    private func send(_ change: ChannelChange) async throws -> FfiRefreshStatus? {
        let operations = session.operations()
        switch change {
        case .creation(let new):
            let request = FfiCreateChannelRequest(
                name: new.name, type: new.kind.wireName, topic: nil, parentId: new.categoryId,
                accessRoles: nil)
            return try await operations.createChannel(request: request).refresh
        case .name(let name, let id):
            let request = FfiUpdateChannelRequest(name: name, topic: nil)
            return try await operations.updateChannel(channelId: id, request: request).refresh
        case .topic(let topic, let id):
            // The server takes no topic without a name.
            guard let name = try item(id).name else { throw FfiOperationError.InvalidData }
            let request = FfiUpdateChannelRequest(name: name, topic: topic)
            return try await operations.updateChannel(channelId: id, request: request).refresh
        case .place(let move):
            let request = try administrationChannelMove(
                channels: current, channelId: move.channelId, parentId: move.categoryId,
                neighbour: move.neighbour)
            guard let request else { return nil }
            return try await operations.moveChannel(channelId: move.channelId, request: request)
                .refresh
        case .newRole(let role, let id):
            return try await give(FfiChannelRoleAccess(newRole: role), in: id)
        case .right(let right, let isGranted, let role, let id):
            // Without this a role that was taken off the channel meanwhile would come back.
            guard var access = try item(id).access.first(where: { $0.roleId == role }) else {
                throw FfiOperationError.NotFound
            }
            access[right] = isGranted
            return try await give(access, in: id)
        case .roleRemoval(let role, let id):
            return try await operations.removeChannelRole(channelId: id, roleId: role).refresh
        case .deletion(let id):
            return try await operations.deleteChannel(channelId: id).refresh
        }
    }

    private func give(_ access: FfiChannelRoleAccess, in id: String) async throws
        -> FfiRefreshStatus
    {
        try await session.operations().updateChannelPermissions(
            channelId: id, roleId: access.roleId, request: access.request
        ).refresh
    }

    private func item(_ id: String) throws -> FfiChannelItem {
        guard let item = current.first(where: { $0.id == id }) else {
            throw FfiOperationError.NotFound
        }
        return item
    }
}

extension ChannelChange {
    /// Whether somebody else did the same just before.
    fileprivate func isDone(by refusal: FfiOperationError) -> Bool {
        if case .deletion = self { refusal.saysItIsGone } else { false }
    }
}

private struct PendingChange {
    let id: Int
    let change: ChannelChange
    /// The server took it, and the SDK has read what became of it.
    var isAnswered = false
}

/// What somebody can change about a channel, without the unread marks, which change all the time.
private struct ChannelFacts: Equatable {
    let id: String
    let name: String?
    let topic: String?
    let position: Int64?
    let parentId: String?
    let access: [FfiChannelRoleAccess]

    init(_ item: FfiChannelItem) {
        (id, name, topic) = (item.id, item.name, item.topic)
        (position, parentId, access) = (item.position, item.parentId, item.access)
    }
}

extension FfiChannelKind {
    fileprivate var wireName: String {
        switch self {
        case .text: "text"
        case .voice: "voice"
        case .category: "category"
        }
    }
}
