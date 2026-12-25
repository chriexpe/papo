//! Signing in on a saved server, also again as an account that is saved there: the server's
//! password if it has one, then the account. The host puts the channels in its place once the
//! account is in.

import PapoFFI
import PapoModel
import SwiftUI

struct SignInForm: View {
    let server: FfiSavedServer
    /// The account that signs in again; nil for one that is not saved here.
    let account: FfiAccountId?

    private struct Subject: Hashable {
        let serverId: String
        let account: FfiAccountId?
    }

    @Environment(AppModel.self) private var model

    var body: some View {
        SignInSteps(server: server, account: account, username: savedUsername)
            // Starts over for another one: nothing typed for a server may go to the next.
            .id(Subject(serverId: server.id, account: account))
    }

    private var savedUsername: String {
        model.accounts.accounts.first { $0.id == account }?.username ?? ""
    }
}

private struct SignInSteps: View {
    let server: FfiSavedServer
    let account: FfiAccountId?

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var signIn: SignIn?
    @State private var entry: AccountEntry
    /// Whether something was sent from here. The keyboard then stays for the next step.
    @State private var isUnderWay = false

    init(server: FfiSavedServer, account: FfiAccountId?, username: String) {
        self.server = server
        self.account = account
        _entry = State(wrappedValue: AccountEntry(username: username))
    }

    var body: some View {
        FormColumn {
            if let signIn, signIn.step != .connecting {
                // Outside the steps, or its picture would load anew with each of them.
                ServerHeader(signIn: signIn)
                fields(signIn)
            } else {
                ConnectingLine()
            }
        }
        .task { await follow() }
    }

    @ViewBuilder private func fields(_ signIn: SignIn) -> some View {
        switch signIn.step {
        case .serverPassword:
            UnlockFields(signIn: signIn, isUnderWay: $isUnderWay)
            changeServer(signIn)
        case .credentials:
            CredentialsFields(signIn: signIn, entry: $entry, isUnderWay: $isUnderWay)
            if !entry.isNew { recover(signIn) }
            changeServer(signIn)
        case .connecting, .done:
            ConnectingLine()
        }
    }

    private func recover(_ signIn: SignIn) -> some View {
        LinkButton(name: "Use a recovery link") {
            // The panel that this may be in would lie over the page.
            dismiss()
            model.recover(server: server.id)
        }
        .disabled(signIn.isBusy)
        .accessibilityIdentifier("use-recovery-link")
    }

    @ViewBuilder private func changeServer(_ signIn: SignIn) -> some View {
        if signIn.canChangeServer(model.accounts) {
            LinkButton(name: "Connect to another server") {
                Task { await signIn.removeServer() }
            }
            .disabled(signIn.isBusy)
            .accessibilityIdentifier("change-server")
        }
    }

    /// Starts again when following fails: a form that stopped changing would never let anyone in.
    private func follow() async {
        while !Task.isCancelled, !model.client.isClosed() {
            if signIn == nil {
                // Refused only when the server or the account is gone, and then this form goes too.
                signIn = try? SignIn(client: model.client, server: server, account: account)
            }
            try? await signIn?.follow()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}
