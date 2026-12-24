//! What opens over Chats and Servers: adding a server or an account, and the questions before
//! signing out and removing.

import PapoFFI
import PapoModel
import SwiftUI

enum ServerSheet: Identifiable {
    case addServer
    case addAccount(FfiSavedServer)
    case signOut(FfiSavedAccount, serverName: String)
    case remove(FfiSavedServer, name: String)

    var id: [String] {
        switch self {
        case .addServer: ["add-server"]
        case .addAccount(let server): ["add-account", server.id]
        case .signOut(let account, _): ["sign-out", account.id.serverId, account.id.userId]
        case .remove(let server, _): ["remove", server.id]
        }
    }
}

extension View {
    /// Goes on what stays on the screen when the server or account is gone.
    func serverSheet(_ sheet: Binding<ServerSheet?>) -> some View {
        modifier(ServerSheets(sheet: sheet))
    }
}

private struct ServerSheets: ViewModifier {
    @Binding var sheet: ServerSheet?

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(item: $sheet) { sheet in view(sheet) }
    }

    @ViewBuilder private func view(_ sheet: ServerSheet) -> some View {
        switch sheet {
        case .addServer:
            Panel(title: "Add a server") {
                AddServerForm { serverId in
                    self.sheet = nil
                    model.show(serverId: serverId)
                }
            }
        case .addAccount(let server):
            AddAccountPanel(server: server, isRestoring: model.isRestoring(server))
        case .signOut(let account, let serverName):
            Confirmation(
                question: String(localized: "Sign out of \(serverName)?"),
                detail: String(
                    localized: "Ends @\(account.username)’s session on this device."),
                action: "Sign out"
            ) { model.signOut(account) }
        case .remove(let server, let name):
            Confirmation(
                question: String(localized: "Remove server?"),
                detail: String(
                    localized:
                        "\(name) leaves this phone. Your account and messages stay on the server."),
                action: "Remove"
            ) { model.remove(server) }
        }
    }
}

/// Signing in as one more account of a server. Closes once the server shows whom it signed in.
private struct AddAccountPanel: View {
    let server: FfiSavedServer
    /// The account that the server shows still gets its first session by itself.
    @State var isRestoring: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let shown = model.accounts.activeAccount(of: server.id)?.id
        let session = shown.flatMap { model.accounts.sessions[$0] }.map(ObjectIdentifier.init)
        Panel(title: "Add account") { SignInForm(server: server, account: nil) }
            .onChange(of: shown) { dismiss() }
            // Someone who signs in as the account that shows already gets another session.
            .onChange(of: session) { _, session in
                guard session != nil else { return }
                if !isRestoring { dismiss() }
                isRestoring = false
            }
    }
}

extension AppModel {
    /// Whether the account that the server shows is on its way without anybody signing in.
    fileprivate func isRestoring(_ server: FfiSavedServer) -> Bool {
        guard let account = accounts.activeAccount(of: server.id)?.id,
            accounts.sessions[account] == nil
        else { return false }
        return !AccountStanding(client: client, account: account).needsSignIn
    }
}
