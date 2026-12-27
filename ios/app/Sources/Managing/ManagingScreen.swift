//! One page of a server's settings, for as long as the account that it was opened with is open and may
//! change what is on it.

import PapoFFI
import PapoModel
import SwiftUI

struct ManagingScreen: View {
    /// Nil for the page that leads to all the others.
    let page: ManagingPage?
    let account: FfiAccountId

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let account = model.open[account] {
                // An account that signs in again is another one, with another session.
                AllowedPage(page: page, account: account).id(ObjectIdentifier(account))
            } else {
                WithoutAccount(account: account, ground: .sidebar)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

private struct AllowedPage: View {
    let page: ManagingPage?
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            switch page {
            case nil: ManagingOverview(account: account)
            case .general: ServerGeneralPage(account: account)
            case .channels: ServerChannelsPage(account: account)
            case .roles: ServerRolesPage(account: account)
            case .people: ServerPeoplePage(account: account)
            }
        }
        // Somebody may take the right away meanwhile.
        .onChange(of: isAllowed) { _, isAllowed in
            if !isAllowed { model.navigation.close(.managing(page, account: account.id)) }
        }
    }

    private var isAllowed: Bool {
        page.map(account.rights.pages.contains) ?? !account.rights.pages.isEmpty
    }
}
