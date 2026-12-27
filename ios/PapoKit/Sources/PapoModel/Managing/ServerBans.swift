//! Banning people from a server and letting them back.

public import Observation
public import PapoFFI

/// Somebody is banned, or may come back.
public struct BanChange: Sendable {
    public let person: String
    public let isBanned: Bool

    public init(person: String, isBanned: Bool) {
        (self.person, self.isBanned) = (person, isBanned)
    }
}

/// The bans that the account of one exact session asks for. Another session gets fresh ones.
@MainActor
@Observable
public final class ServerBans {
    private var changing: Set<String> = []
    private let session: FfiSession

    init(_ session: FfiSession) { self.session = session }

    /// Whether a ban of this person, or the end of one, is on its way.
    public func isChanging(_ person: String) -> Bool { changing.contains(person) }

    /// Has the server take the change, and the SDK read what became of it. Does nothing while an
    /// earlier one about the same person is on its way. Throws when the server did not take it or did
    /// not answer; nothing is sent twice.
    public func carryOut(_ change: BanChange) async throws {
        let person = change.person
        guard changing.insert(person).inserted else { return }
        defer { changing.remove(person) }
        do {
            let refresh = try await session.operations().setBanned(
                userId: person, banned: change.isBanned
            ).refresh
            await session.readAgain(.member(userId: person), after: refresh)
        } catch FfiOperationError.Unknown(let reason) {
            // It may have been taken, which the server tells.
            _ = try? await session.operations().refreshMetadata(scope: .member(userId: person))
            throw FfiOperationError.Unknown(reason: reason)
        }
    }
}

/// Why somebody cannot be banned at all.
public enum BanBarrier: Sendable {
    case isOwner, isSelf
    /// The server has not said yet whose it is.
    case unknownOwner
}

extension OpenAccount {
    /// Nil when this person can be banned, or is.
    public func banBarrier(of person: String) -> BanBarrier? {
        guard person != id.userId else { return .isSelf }
        guard let server = facts.server else { return .unknownOwner }
        return server.ownerId == person ? .isOwner : nil
    }
}
