//! The first setup of a server: the account that will own it, then its name.

import PapoModel
import SwiftUI

struct ServerSetupForm: View {
    let setup: ServerSetup
    let changeServer: () -> Void
    let added: (_ serverId: String) -> Void

    @State private var owner = AccountEntry(isNew: true)
    @State private var name = ""
    @FocusState private var ownerField: AccountEntry.Field?
    @FocusState private var isNaming: Bool

    var body: some View {
        FormColumn {
            switch setup.step {
            case .owner: ownerStep
            case .name: nameStep
            case .done: ConnectingLine()
            }
            if !isDone {
                LinkButton(name: "Connect to another server", action: changeServer)
                    .disabled(setup.isBusy)
                    .accessibilityIdentifier("change-server")
            }
        }
        // Either step can be the last: someone else may set the server up meanwhile. Whoever left
        // the form by then is not taken to the server. It is in the list.
        .onChange(of: setup.step) { _, step in
            if case .done(let serverId) = step { added(serverId) }
        }
    }

    private var isDone: Bool {
        if case .done = setup.step { true } else { false }
    }

    @ViewBuilder private var ownerStep: some View {
        StepTitle(
            title: "This server hasn’t been set up yet.",
            detail: "Your account will be its owner.")
        AccountFields(
            entry: $owner, focus: $ownerField, changed: setup.forgetProblem, submit: useOwner)
        problem(tryAgain: useOwner)
        if owner.isNew {
            MainButton(
                name: setup.isBusy ? "Creating account…" : "Create account", isBusy: setup.isBusy,
                action: useOwner
            )
            .accessibilityIdentifier("create-account")
        } else {
            MainButton(name: "Continue", isBusy: setup.isBusy, action: useOwner)
                .accessibilityIdentifier("continue")
        }
        AccountChoice(isNew: $owner.isNew, changed: setup.forgetProblem)
            .disabled(setup.isBusy)
    }

    @ViewBuilder private var nameStep: some View {
        StepTitle(title: "Name your server")
        FormField(name: "Server name") {
            isNaming = true
        } input: {
            TextField("Server name", text: $name, prompt: Text(verbatim: ""))
                .accessibilityLabel(Text("Server name"))
                .textInputAutocapitalization(.words)
                .focused($isNaming)
                .submitLabel(.go)
                .onSubmit(create)
                .accessibilityIdentifier("server-name")
        }
        .onChange(of: name) {
            name = name.limited(to: .serverName)
            setup.forgetProblem()
        }
        .onAppear { isNaming = true }
        problem(tryAgain: create)
        MainButton(
            name: setup.isBusy ? "Creating server…" : "Create server", isBusy: setup.isBusy,
            action: create
        )
        .accessibilityIdentifier("create-server")
    }

    @ViewBuilder private func problem(tryAgain: @escaping () -> Void) -> some View {
        if let problem = setup.problem {
            FeedbackLineView(line: FeedbackLine(problem), tryAgain: tryAgain)
        }
    }

    private func useOwner() {
        if let field = owner.incomplete {
            ownerField = field
            return
        }
        Task {
            await setup.use(
                username: owner.trimmedUsername, password: owner.password, isNew: owner.isNew)
            // The account exists now, also when the server's name leads back here.
            if setup.step != .owner { owner.isNew = false }
        }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isNaming = true
            return
        }
        Task { await setup.create(name: trimmed) }
    }
}

private struct StepTitle: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?

    var body: some View {
        VStack(spacing: 4) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail).font(.subheadline).foregroundStyle(Color.papoMuted)
            }
        }
        .multilineTextAlignment(.center)
    }
}
