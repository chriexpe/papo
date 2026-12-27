//! Adding a server: its address, and the setup of one that nobody has configured yet, in the same
//! place. Signing in on it is `SignInForm`'s.

import PapoFFI
import PapoModel
import SwiftUI

struct AddServerForm: View {
    /// There is no server yet, and nothing else on the page says what this is.
    var welcomes = false
    let added: (_ serverId: String) -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        AddServerSteps(client: model.client, welcomes: welcomes, added: added)
    }
}

private struct AddServerSteps: View {
    let welcomes: Bool
    let added: (_ serverId: String) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var adding: AddingServer
    @FocusState private var isTyping: Bool
    @State private var connecting: Task<Void, Never>?

    init(
        client: FfiClient, welcomes: Bool, added: @escaping (_ serverId: String) -> Void
    ) {
        self.welcomes = welcomes
        self.added = added
        _adding = State(wrappedValue: AddingServer(client: client))
    }

    var body: some View {
        if let setup = adding.setup {
            ServerSetupForm(setup: setup, changeServer: adding.changeServer, added: added)
        } else {
            address
        }
    }

    private var address: some View {
        FormColumn {
            if welcomes { Welcome() }
            VStack(alignment: .leading, spacing: 8) {
                FormField(name: "Server address") {
                    isTyping = true
                } input: {
                    TextField(
                        "Server address", text: $adding.typed,
                        prompt: Text(verbatim: "papo.example")
                    )
                    .accessibilityLabel(Text("Server address"))
                    .typesAddress()
                    .focused($isTyping)
                    .submitLabel(.go)
                    .onSubmit(connect)
                    .accessibilityIdentifier("server-address")
                }
                if let line {
                    FeedbackLineView(line: FeedbackLine(line), tryAgain: connect, open: added)
                        .padding(.horizontal, 16)
                }
            }
            MainButton(
                name: adding.isBusy ? "Connecting…" : "Connect", isBusy: adding.isBusy,
                action: connect
            )
            .accessibilityIdentifier("connect")
            if welcomes {
                LinkButton(name: "Use a recovery link") { model.recover() }
                    .accessibilityIdentifier("use-recovery-link")
            }
        }
        // Back from iOS's question about the local network, or from its Settings.
        .onChange(of: phase) {
            if phase == .active, line == .localNetwork { connect() }
        }
        .onDisappear { connecting?.cancel() }
    }

    private var line: AddingServer.Line? { adding.line(isEditing: isTyping) }

    private func connect() {
        // The keyboard can send again meanwhile.
        guard !adding.isBusy else { return }
        guard !adding.isEmpty else {
            isTyping = true
            return
        }
        connecting = Task {
            let serverId = await adding.connect(saved: model.accounts.servers)
            // Whoever left the form meanwhile is not taken to the server. It is in the list.
            if let serverId, !Task.isCancelled { added(serverId) }
        }
    }
}
