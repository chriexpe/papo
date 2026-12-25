//! Moving a saved server to another place among the others. The SDK stores the order; the new one
//! shows from the moment it was asked for.

public import Observation
public import PapoFFI

/// One place up or down in the list.
public enum ServerStep: CaseIterable, Sendable {
    case up
    case down
}

/// The saved servers, in the order that the person asked for last.
@MainActor
@Observable
final class ServerOrder {
    /// As the SDK published them. Its changes name places in this list.
    private(set) var saved: [FfiSavedServer] = []
    /// What was asked for, until the SDK's list has it.
    private var wished: [String]?
    /// How often an order was asked for.
    @ObservationIgnored private var asked = 0
    /// The last order on its way. The SDK takes one after the other.
    @ObservationIgnored private var storing: Task<Void, any Error>?

    var servers: [FfiSavedServer] {
        guard let wished else { return saved }
        return saved.arranged(by: wished)
    }

    func show(_ saved: [FfiSavedServer]) {
        self.saved = saved
        settle()
    }

    /// The servers are in this order when it returns. The task ends once it is stored, or a later one
    /// took its place. When it cannot be stored, the SDK's list shows again as it is.
    func arrange(_ order: [String], in client: FfiClient) -> Task<Void, any Error> {
        wished = order
        asked += 1
        let own = asked
        let earlier = storing
        let task = Task {
            _ = await earlier?.result
            // Only the last order counts.
            guard own == asked else { return }
            do {
                try await client.store(order)
            } catch {
                guard own == asked else { return }
                storing = nil
                wished = nil
                throw error
            }
            guard own == asked else { return }
            storing = nil
            settle()
        }
        storing = task
        return task
    }

    /// Lets go of the order once the SDK's list has it. While one is on its way, that list can still
    /// go back to an earlier one.
    private func settle() {
        if storing == nil, servers == saved { wished = nil }
    }
}

extension Accounts {
    /// The servers' IDs with this one a step further, or nil where that leads nowhere.
    public func order(moving serverId: String, _ step: ServerStep) -> [String]? {
        var order = servers.map(\.id)
        guard let from = order.firstIndex(of: serverId) else { return nil }
        let to = step == .up ? from - 1 : from + 1
        guard order.indices.contains(to) else { return nil }
        order.swapAt(from, to)
        return order
    }
}

extension [FfiSavedServer] {
    /// Those that `order` does not know follow in the order they have, as the SDK adds a server.
    /// Those that are gone are left out.
    func arranged(by order: [String]) -> [FfiSavedServer] {
        order.compactMap { id in first { $0.id == id } } + filter { !order.contains($0.id) }
    }
}

extension FfiClient {
    /// The SDK takes only the whole list, with each server once. One that came or went since `order`
    /// was made is fitted in, and so is one that does so while this is on its way.
    @MainActor
    fileprivate func store(_ order: [String]) async throws {
        while true {
            let saved = savedServers
            do {
                return try await reorderServers(serverIds: saved.arranged(by: order).map(\.id))
            } catch {
                // With the same servers as before, they are not why it failed.
                guard Set(saved.map(\.id)) != Set(savedServers.map(\.id)) else { throw error }
            }
        }
    }

    private var savedServers: [FfiSavedServer] {
        let list = observeServers()
        defer { list.cancel() }
        return list.snapshot().servers
    }
}
