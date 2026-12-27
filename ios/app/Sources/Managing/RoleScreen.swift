//! The pages of one role, for as long as it is there and the account may manage roles.

import PapoFFI
import PapoModel
import SwiftUI

/// Where one role is changed.
enum RolePlace: Hashable {
    /// What it is and what it gives.
    case role
    /// Who has it.
    case holders
}

struct RoleScreen: View {
    let role: String
    let place: RolePlace
    let account: FfiAccountId

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let account = model.open[account] {
                // An account that signs in again is another one, with another session.
                RoleOfAccount(role: role, place: place, account: account)
                    .id(ObjectIdentifier(account))
            } else {
                WithoutAccount(account: account, ground: .sidebar)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

private struct RoleOfAccount: View {
    let role: String
    let place: RolePlace
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    /// Shows while the page of a role that is gone moves away.
    @State private var last: FfiServerRole?

    var body: some View {
        let current = account.roles[role]
        ZStack {
            if let shown = current ?? last {
                switch place {
                case .role: RolePage(role: shown, account: account)
                case .holders: RoleHoldersPage(role: shown, account: account)
                }
            } else {
                // Right after a new sign-in.
                SettingsPage(name: ManagingPage.roles.name) {
                    ProgressView()
                        .accessibilityLabel("Loading")
                        .frame(maxWidth: .infinity)
                        .settingsRow()
                }
            }
        }
        .onChange(of: current, initial: true) { _, current in
            if let current { last = current }
        }
        // Somebody may delete it, or take the right away meanwhile.
        .onChange(
            of: account.roles.isGone(role) || account.rights.forbids(.roles), initial: true
        ) { _, isOver in
            if isOver { model.navigation.close(.role(role, place, account: account.id)) }
        }
    }
}
