//! What every screen shares while the SDK's client is open: the saved accounts, the open ones, the
//! server that shows, and where the user is.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class AppModel {
    let client: FfiClient
    let accounts: Accounts
    let open = OpenAccounts()
    let direct = DirectList()
    let shown: ShownServer
    let badges = ServerBadges()
    let outcomes = Outcomes()
    let search: PlaceSearch
    let navigation: Navigation
    let pictures = Pictures()
    let video = PlayingVideo()
    let sound = SoundPlayer()
    let sharing = FileSharing()

    init(client: FfiClient) {
        self.client = client
        accounts = Accounts(client: client)
        shown = ShownServer(client: client, accounts: accounts)
        search = PlaceSearch(
            accounts: accounts, open: open, direct: direct, shown: shown, language: .shown)
        navigation = Navigation(search: search)
    }

    /// The account that Chats shows; nil while it restores and when it has to sign in.
    var shownAccount: OpenAccount? {
        shown.account.flatMap { open[$0.id] }
    }

    /// What was started in a conversation ends with it.
    func closeMedia() {
        video.close()
        sound.close()
        sound.files.removeAll()
        sharing.cancel()
    }

    /// Follows the client for as long as the app shows it.
    func follow() async {
        async let accounts: Void = keepFollowing { try await self.accounts.follow() }
        async let badges: Void = keepFollowing { try await self.badges.follow(self.client) }
        async let open: Void = open.follow(self.accounts)
        async let direct: Void = direct.follow(self.accounts)
        async let shown: Void = shown.restore()
        async let search: Void = search.follow()
        // The app may have ended in the middle of a sign-out.
        async let leaving: Void? = try? client.finishLeaving()
        _ = await (accounts, badges, open, direct, shown, search, leaving)
    }

    /// Starts again from what is known then when following fails.
    func keepFollowing(_ follow: () async throws -> Void) async {
        while !Task.isCancelled, !client.isClosed() {
            try? await follow()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}
