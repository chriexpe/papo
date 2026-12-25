//! What an account changes about itself on its server: its presence, its pictures and its texts. What
//! its profile says is read by `PersonProfile`, as anybody's is.

public import Observation
public import PapoFFI

/// The changes of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class OwnProfile {
    /// What was chosen last, here or on another device: as the server confirmed it or as everybody
    /// hears it, whichever came later. Someone of whom nothing was heard yet is available.
    public private(set) var presence = OwnPresence.available

    private var changing: Set<ProfileChange.Part> = []
    private let session: FfiSession
    /// The presence that was heard last. Nil without a connection.
    @ObservationIgnored private var heard: OwnPresence?

    init(_ session: FfiSession) { self.session = session }

    /// Whether a change of this part is on its way.
    public func isChanging(_ part: ProfileChange.Part) -> Bool { changing.contains(part) }

    /// Has the server take the change, and the SDK read what became of it. Does nothing while an
    /// earlier change of the same part is on its way. Throws when the server did not take it or did not
    /// answer; nothing is sent twice.
    public func carryOut(_ change: ProfileChange) async throws {
        guard changing.insert(change.part).inserted else { return }
        defer { changing.remove(change.part) }
        let refresh: FfiRefreshStatus
        do {
            refresh = try await send(change).refresh
        } catch FfiOperationError.Unknown(let reason) {
            // It may have been taken, which the profile tells.
            _ = try? await session.loadProfiles(userIds: [session.account().userId])
            throw FfiOperationError.Unknown(reason: reason)
        }
        if case .presence(let chosen) = change { presence = chosen }
        await session.readAgain(.profile(userId: session.account().userId), after: refresh)
    }

    private func send(_ change: ProfileChange) async throws -> FfiOperationResult {
        let operations = session.operations()
        switch change {
        case .presence(let presence):
            return try await operations.updateStatus(
                request: FfiUpdateStatusRequest(status: presence.status))
        case .text(let text, let words):
            return try await operations.changeProfile(change: text.change(to: words))
        case .photo(let picture, let crop):
            return try await operations.updateAvatarFromImage(
                source: picture.file, quarterTurns: crop.quarterTurns, crop: crop.area)
        case .banner(let picture, let crop):
            return try await operations.updateBannerFromImage(
                source: picture.file, quarterTurns: crop.quarterTurns, crop: crop.area)
        case .noBanner:
            return try await operations.updateBanner(
                request: FfiUpdateBannerRequest(banner: "", bannerFormat: ""))
        }
    }

    /// Follows what everybody hears of the account's presence, until the task is cancelled. `roster` is
    /// the session's.
    func follow(_ roster: Roster) async {
        let userId = session.account().userId
        for await mark in Observations({ roster[userId]?.presence }) {
            hear(OwnPresence(mark))
        }
    }

    /// The list of people changes with everyone in it, and what was heard before is no news: a choice
    /// that the server just confirmed would be undone until everybody hears of it.
    private func hear(_ news: OwnPresence?) {
        guard news != heard else { return }
        heard = news
        if let news { presence = news }
    }
}
