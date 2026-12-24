//! The two steps of signing in that ask for something: a private server's password, and the
//! account.

import PapoModel
import SwiftUI

struct UnlockFields: View {
    let signIn: SignIn
    @Binding var isUnderWay: Bool

    private enum Field {
        case serverPassword
    }

    @State private var password = ""
    @FocusState private var focus: Field?

    var body: some View {
        PasswordField(
            name: "Server password", identifier: "server-password", content: .password,
            text: $password, focus: $focus, value: .serverPassword
        )
        .submitLabel(.go)
        .onSubmit(unlock)
        .onChange(of: password) { signIn.forgetProblem() }
        .onAppear { if isUnderWay { focus = .serverPassword } }
        SignInProblem(signIn: signIn, tryAgain: unlock)
        MainButton(
            name: signIn.isBusy ? "Unlocking…" : "Unlock", isBusy: signIn.isBusy, action: unlock
        )
        .accessibilityIdentifier("unlock")
    }

    private func unlock() {
        guard !password.isEmpty else {
            focus = .serverPassword
            return
        }
        isUnderWay = true
        Task {
            await signIn.unlock(serverPassword: password)
            if signIn.problem == .wrongServerPassword { focus = .serverPassword }
        }
    }
}

struct CredentialsFields: View {
    let signIn: SignIn
    /// The form's own, so that it outlives a detour to the server's password.
    @Binding var entry: AccountEntry
    @Binding var isUnderWay: Bool

    @Environment(AppModel.self) private var model
    @FocusState private var focus: AccountEntry.Field?

    var body: some View {
        AccountFields(
            entry: $entry, focus: $focus, changed: signIn.forgetProblem, submit: submit
        )
        .onAppear { if isUnderWay { focus = entry.incomplete ?? .password } }
        SignInProblem(signIn: signIn, tryAgain: submit)
        if entry.isNew {
            MainButton(
                name: signIn.isBusy ? "Creating account…" : "Create account",
                isBusy: signIn.isBusy, action: submit
            )
            .accessibilityIdentifier("create-account")
        } else {
            MainButton(
                name: signIn.isBusy ? "Signing in…" : "Sign in", isBusy: signIn.isBusy,
                action: submit
            )
            .accessibilityIdentifier("sign-in")
        }
        // Signing in again is for the same account: another one would be created and refused.
        if signIn.account == nil {
            AccountChoice(isNew: $entry.isNew, changed: signIn.forgetProblem)
                .disabled(signIn.isBusy)
        }
    }

    private func submit() {
        if let field = entry.incomplete {
            focus = field
            return
        }
        isUnderWay = true
        Task {
            if entry.isNew {
                await signIn.register(username: entry.trimmedUsername, password: entry.password)
                // It exists now: signing in is what is left to do.
                if signIn.hasRegistered { entry.isNew = false }
            } else {
                await signIn.signIn(username: entry.trimmedUsername, password: entry.password)
            }
            switch signIn.problem {
            case .wrongCredentials: focus = .password
            case .usernameTaken: focus = .username
            default: break
            }
            // The form is gone by then, and the channels are in its place.
            if signIn.step == .done {
                model.outcomes.confirm(String(localized: "Connected to \(signIn.serverName)"))
            }
        }
    }
}

private struct SignInProblem: View {
    let signIn: SignIn
    let tryAgain: () -> Void

    var body: some View {
        if let problem = signIn.problem {
            FeedbackLineView(
                line: signIn.mayLackLocalNetwork ? .localNetwork : FeedbackLine(problem),
                tryAgain: tryAgain)
        }
    }
}
