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
    let shown: ShownServer
    let navigation = Navigation()
    let pictures = Pictures()

    init(client: FfiClient) {
        self.client = client
        accounts = Accounts(client: client)
        shown = ShownServer(client: client, accounts: accounts)
    }

    /// The account that Chats shows; nil while it restores and when it has to sign in.
    var shownAccount: OpenAccount? {
        shown.account.flatMap { open[$0.id] }
    }

    /// Follows the client for as long as the app shows it.
    func follow() async {
        async let accounts: Void = followAccounts()
        async let open: Void = open.follow(self.accounts)
        async let shown: Void = shown.restore()
        _ = await (accounts, open, shown)
    }

    /// Starts again from what is saved when following fails.
    private func followAccounts() async {
        while !Task.isCancelled, !client.isClosed() {
            try? await accounts.follow()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}
