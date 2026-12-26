//! What an account changes about its server as a whole. What the server says of itself then is read by
//! `ServerFacts`.

public import Observation
public import PapoFFI

/// The changes of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class ServerManagement {
    private var changing: Set<ServerChange.Part> = []
    private let session: FfiSession

    init(_ session: FfiSession) { self.session = session }

    /// Whether a change of this part is on its way.
    public func isChanging(_ part: ServerChange.Part) -> Bool { changing.contains(part) }

    /// Has the server take the change, and the SDK read what became of it. Does nothing while an
    /// earlier change of the same part is on its way. Throws when the server did not take it or did not
    /// answer; nothing is sent twice.
    public func carryOut(_ change: ServerChange) async throws {
        guard changing.insert(change.part).inserted else { return }
        defer { changing.remove(change.part) }
        do {
            let refresh = try await send(change).refresh
            await session.readAgain(.server, after: refresh)
        } catch FfiOperationError.Unknown(let reason) {
            // It may have been taken, which the server tells.
            _ = try? await session.operations().refreshMetadata(scope: .server)
            throw FfiOperationError.Unknown(reason: reason)
        }
    }

    private func send(_ change: ServerChange) async throws -> FfiOperationResult {
        let operations = session.operations()
        // Nothing but what the person changed.
        var request = FfiPatchServerRequest(
            name: nil, iconBlob: nil, iconFormat: nil, password: nil, public: nil)
        switch change {
        case .name(let name): request.name = name
        case .open: request.public = true
        case .closed(let password):
            (request.public, request.password) = (false, SecretBytes(password.utf8))
        case .picture(let picture, let crop):
            return try await operations.updateServerImage(
                source: picture.file, quarterTurns: crop.quarterTurns, crop: crop.area)
        }
        return try await operations.patchServer(request: request)
    }
}
