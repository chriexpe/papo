//! What an account changes about its server's own emoji. Which ones there are is `CustomEmojis`' to
//! say.

public import Observation
public import PapoFFI

/// The changes of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class EmojiManagement {
    private var changing: Set<EmojiChange.Part> = []
    private let session: FfiSession

    init(_ session: FfiSession) { self.session = session }

    /// Whether a change of this part is on its way.
    public func isChanging(_ part: EmojiChange.Part) -> Bool { changing.contains(part) }

    /// Lists the emoji again. No server tells anybody of one that was deleted. When it cannot, those
    /// that are known stay.
    public func readAgain() async { try? await session.refreshEmojiCatalog() }

    /// Has the server take the change. Does nothing while an earlier change of the same part is on its
    /// way. Deleting one that is gone already is no failure. Throws when the server did not take it or
    /// did not answer; nothing is sent twice.
    public func carryOut(_ change: EmojiChange) async throws {
        guard changing.insert(change.part).inserted else { return }
        defer { changing.remove(change.part) }
        do {
            try await send(change)
        } catch FfiOperationError.Unknown(let reason) {
            // It may have been taken, which the list tells.
            await readAgain()
            throw FfiOperationError.Unknown(reason: reason)
        }
    }

    private func send(_ change: EmojiChange) async throws {
        let operations = session.operations()
        switch change {
        case .add(let picture, let crop, let name):
            _ = try await operations.createEmojiFromImage(
                name: name, source: picture.file, quarterTurns: crop?.quarterTurns ?? 0,
                crop: crop?.area)
        case .delete(let id, _):
            do {
                _ = try await operations.deleteEmoji(emojiId: id)
            } catch let refusal as FfiOperationError where refusal.saysItIsGone {
                await readAgain()
            }
        }
    }
}
