//! A new password for somebody who cannot sign in: the link that the owner of their server gave them,
//! the server that it is for, and the password. The person always says which server: a link that
//! somebody made up could name another one.

import PapoFFI
import PapoModel
import SwiftUI

struct RecoveryPage: View {
    @Environment(AppModel.self) private var model
    /// Goes with the page, and the link and the password with it.
    @State private var recovery: Recovery?

    var body: some View {
        ZStack {
            // Until the servers are known nobody can choose one.
            if let recovery, model.accounts.isLoaded {
                RecoveryForm(recovery: recovery).id(ObjectIdentifier(recovery))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .placeBar { PageTitle(name: String(localized: "Recovery link")) }
        .onChange(of: model.recoveryRequest, initial: true) { _, request in
            guard let request else { return }
            model.recoveryRequest = nil
            recovery = Recovery(client: model.client, link: request.link, server: request.server)
        }
    }
}

private struct RecoveryForm: View {
    let recovery: Recovery

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    /// Whoever leaves the form while the password is on its way hears of it in the pill.
    @State private var isShown = false
    @FocusState private var focus: Recovery.Field?

    var body: some View {
        FormColumn {
            Text("The owner of your server can give you a link that sets a new password.")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .multilineTextAlignment(.center)
            link
            RecoveryPlace(recovery: recovery, focus: $focus)
            password
            if let problem = recovery.problem, isAboutAll(problem) {
                FeedbackLineView(line: FeedbackLine(problem), tryAgain: save)
            }
            MainButton(
                name: recovery.isBusy ? "Saving…" : "Save", isBusy: recovery.isBusy, action: save
            )
            .accessibilityIdentifier("save-password")
        }
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
    }

    @ViewBuilder private var link: some View {
        @Bindable var recovery = recovery
        VStack(alignment: .leading, spacing: 8) {
            FormField(name: "Recovery link") {
                focus = .link
            } input: {
                TextField("Recovery link", text: $recovery.link, prompt: Text(verbatim: ""))
                    .typesAddress()
                    .focused($focus, equals: .link)
                    .submitLabel(.next)
                    .onSubmit { focus = recovery.incomplete ?? .password }
                    // iOS keeps a picture of the app for its switcher.
                    .opacity(phase == .active ? 1 : 0)
                    .accessibilityIdentifier("recovery-link")
            }
            if let linkProblem {
                FeedbackLineView(line: linkProblem).padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder private var password: some View {
        @Bindable var recovery = recovery
        VStack(alignment: .leading, spacing: 8) {
            PasswordField(
                name: "New password", identifier: "new-password", content: .newPassword,
                text: $recovery.password, focus: $focus, value: .password
            )
            .submitLabel(.go)
            .onSubmit(save)
            PasswordRule(isMet: recovery.meetsRule)
        }
    }

    /// Nothing about a link that is still being typed.
    private var linkProblem: FeedbackLine? {
        switch recovery.problem {
        case .invalidLink?: .invalidLink
        case .otherServer?: FeedbackLine(Recovery.Problem.otherServer)
        default: recovery.isLinkInvalid && focus != .link ? .invalidLink : nil
        }
    }

    /// Whether it is said over the button. The others stand under what they are about.
    private func isAboutAll(_ problem: Recovery.Problem) -> Bool {
        switch problem {
        case .invalidLink, .otherServer, .noPlace, .address: false
        case .passwordRefused, .tooManyAttempts, .noAnswer, .unclear, .failed: true
        }
    }

    private func save() {
        // The server is chosen from a menu, which nothing can open for the person.
        if let field = recovery.incomplete, field != .place {
            focus = field
            return
        }
        Task {
            if let server = await recovery.save(saved: model.accounts.servers) {
                model.outcomes.confirm(String(localized: "Password changed."))
                if isShown { showSignIn(on: server) }
            } else if !isShown, let problem = recovery.problem {
                model.outcomes.report(String(localized: FeedbackLine(problem).text))
            }
        }
    }

    private func showSignIn(on server: String) {
        model.shown.show(server)
        model.navigation.showRoot(of: .chats)
    }
}

/// The server that the link is for: one of those that are saved here, or an address.
private struct RecoveryPlace: View {
    let recovery: Recovery
    let focus: FocusState<Recovery.Field?>.Binding

    @Environment(AppModel.self) private var model

    var body: some View {
        let servers = model.accounts.servers
        VStack(alignment: .leading, spacing: 8) {
            if !servers.isEmpty { choice(of: servers) }
            if recovery.place == .other { address }
            if let line {
                FeedbackLineView(line: line).padding(.horizontal, 16)
            }
        }
        // There is nothing to choose from then.
        .onChange(of: servers.isEmpty, initial: true) { _, isEmpty in
            if isEmpty { recovery.place = .other }
        }
    }

    @ViewBuilder private func choice(of servers: [FfiSavedServer]) -> some View {
        @Bindable var recovery = recovery
        FormField(name: "Server") {
        } input: {
            Picker("Server", selection: $recovery.place) {
                if recovery.place == nil {
                    Text("Choose a server").tag(Recovery.Place?.none)
                }
                ForEach(servers, id: \.id) { server in
                    Text(verbatim: model.face(of: server).name)
                        .tag(Recovery.Place?.some(.saved(server.id)))
                }
                Text("Another server").tag(Recovery.Place?.some(.other))
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("recovery-server")
        }
        // Names can be alike, and the link and the password go to this address.
        if let chosen = servers.first(where: { recovery.place == .saved($0.id) }) {
            Text(verbatim: chosen.shortAddress)
                .font(.footnote)
                .foregroundStyle(Color.papoMuted)
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var address: some View {
        @Bindable var recovery = recovery
        FormField(name: "Server address") {
            focus.wrappedValue = .address
        } input: {
            TextField(
                "Server address", text: $recovery.address, prompt: Text(verbatim: "papo.example")
            )
            .typesAddress()
            .focused(focus, equals: .address)
            .submitLabel(.next)
            .onSubmit { focus.wrappedValue = .password }
            .accessibilityIdentifier("server-address")
        }
    }

    private var line: FeedbackLine? {
        switch recovery.problem {
        case .noPlace?: FeedbackLine(Recovery.Problem.noPlace)
        case .address(let line)?: FeedbackLine(line)
        default:
            recovery.isUnencrypted && focus.wrappedValue != .address
                ? FeedbackLine(AddingServer.Line.unencrypted) : nil
        }
    }
}
