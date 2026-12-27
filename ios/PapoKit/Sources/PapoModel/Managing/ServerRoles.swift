//! The roles of a server for the pages that change them: what each one gives, and what an account changes
//! about them and about who has them.

public import Observation
public import PapoFFI

/// The roles of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class ServerRoles {
    /// In the server's order. What the person changed is in them at once, and gone again when the server
    /// does not take it.
    public var all: [FfiServerRole] {
        listed.map { role in
            asked.values.reduce(role) { role, asked in asked.change.applied(to: role) }
        }
    }

    /// Whether the SDK has said which roles there are. Until then no roles mean nothing.
    private var isLoaded = false
    /// As the SDK has them.
    private var listed: [FfiServerRole] = []
    private var asked: [RoleChange.Part: Asked] = [:]
    private let session: FfiSession

    private struct Asked {
        let change: RoleChange
        /// The server took it, and `listed` does not say so yet.
        var isTaken = false
    }

    init(_ session: FfiSession) { self.session = session }

    /// Nil when there is no such role, or the SDK does not know it yet.
    public subscript(role: String) -> FfiServerRole? { all.first { $0.label.id == role } }

    /// Whether the server certainly has no such role any more.
    public func isGone(_ role: String) -> Bool { isLoaded && self[role] == nil }

    /// Whether a change of this part is on its way.
    public func isChanging(_ part: RoleChange.Part) -> Bool { asked[part]?.isTaken == false }

    /// Follows the roles until the session ends or the task is cancelled.
    func follow() async throws {
        let roles = session.observeServerRoles()
        let snapshot = roles.snapshot()
        update(snapshot.items)
        isLoaded = snapshot.version != 0
        try await PapoModel.follow(roles) { update in
            var listed = self.listed
            try listed.apply(update.diffs.map(\.listEdit))
            self.update(listed)
            self.isLoaded = true
        }
    }

    private func update(_ roles: [FfiServerRole]) {
        listed = roles
        asked = asked.filter { !$0.value.isTaken }
    }

    /// Has the server take the change, and the SDK read what became of it. Does nothing while an
    /// earlier change of the same part is on its way. Throws when the server did not take it or did not
    /// answer; nothing is sent twice. Deleting a role that is gone already is no failure.
    public func carryOut(_ change: RoleChange) async throws {
        let part = change.part
        guard !isChanging(part) else { return }
        asked[part] = Asked(change: change)
        do {
            let refresh = try await send(change).refresh
            await session.readAgain(change.scope, after: refresh)
        } catch let refusal as FfiOperationError where change.isDone(by: refusal) {
            _ = try? await session.operations().refreshMetadata(scope: change.scope)
        } catch {
            asked[part] = nil
            if case FfiOperationError.Unknown = error {
                // It may have been taken, which the server tells.
                _ = try? await session.operations().refreshMetadata(scope: change.scope)
            }
            throw error
        }
        let isListed = listed.allSatisfy { change.applied(to: $0) == $0 }
        asked[part] = isListed ? nil : Asked(change: change, isTaken: true)
    }

    private func send(_ change: RoleChange) async throws -> FfiOperationResult {
        let operations = session.operations()
        switch change {
        case .create(let name):
            // Whoever makes it decides next what it gives.
            let nothing = FfiRolePermissions(
                manageServer: false, manageChannels: false, manageRoles: false,
                manageWebhooks: false, banMembers: false, pinMessage: false,
                everyoneMessage: false, sendAttachment: false)
            return try await operations.createRole(
                request: FfiCreateRoleRequest(
                    name: name, color: nil, permissions: nothing, users: nil))
        case .name(let role, let name):
            return try await operations.changeRole(roleId: role, change: .name(name: name))
        case .colour(let role, let colour):
            return try await operations.changeRole(
                roleId: role, change: .colour(colour: colour?.hex))
        case .permission(let role, let permission, let isGiven):
            return try await operations.changeRole(
                roleId: role, change: .permission(permission: permission, given: isGiven))
        case .delete(let role):
            return try await operations.deleteRole(roleId: role)
        case .give(let role, let person):
            return try await operations.assignRole(userId: person, roleId: role)
        case .take(let role, let person):
            return try await operations.removeRole(userId: person, roleId: role)
        }
    }
}

extension RoleChange {
    /// Whether somebody else did the same just before.
    fileprivate func isDone(by refusal: FfiOperationError) -> Bool {
        if case .delete = self { refusal.saysItIsGone } else { false }
    }

    /// What the SDK reads again after it.
    fileprivate var scope: FfiMetadataScope {
        switch self {
        case .create, .name, .colour, .permission, .delete: .roles
        case .give(_, let person), .take(_, let person): .member(userId: person)
        }
    }
}

extension FfiOperationError {
    /// Whether another role has the name already.
    public var isRoleNameTaken: Bool {
        if case .Session(.Request(.problem(_, .roleNameTaken))) = self { true } else { false }
    }
}

extension FfiServerRoleSubscription: SdkSubscription {}

extension FfiServerRoleDiff {
    fileprivate var listEdit: SdkListEdit<FfiServerRole> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}
