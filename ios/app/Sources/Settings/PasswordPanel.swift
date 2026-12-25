//! The form for a new password of an account that is signed in.

import PapoModel
import SwiftUI

struct PasswordPanel: View {
    let server: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var change: PasswordChange
    /// What becomes of a password that is on its way is said here or, once this is gone, in the pill.
    @State private var isShown = false
    @FocusState private var focus: PasswordChange.Field?

    init(account: OpenAccount, username: String, server: String) {
        self.server = server
        _change = State(
            initialValue: PasswordChange(session: account.session, username: username))
    }

    var body: some View {
        Panel(title: "Change password", detents: [.large]) {
            FormColumn {
                Text(
                    "Only for @\(change.username) on \(server). Your other sessions will be signed out."
                )
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                fields
                Toggle("Stay signed in on this device", isOn: $change.staysSignedIn)
                    .padding(.horizontal, 16)
                    .disabled(change.isBusy)
                    .accessibilityIdentifier("stay-signed-in")
                if let problem = change.problem {
                    FeedbackLineView(line: FeedbackLine(problem), tryAgain: save)
                }
                MainButton(
                    name: change.isBusy ? "Saving…" : "Save", isBusy: change.isBusy, action: save
                )
                .accessibilityIdentifier("save-password")
            }
        }
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
    }

    @ViewBuilder private var fields: some View {
        VStack(alignment: .leading, spacing: 8) {
            PasswordField(
                name: "New password", identifier: "new-password", content: .newPassword,
                text: $change.password, focus: $focus, value: .password
            )
            .submitLabel(.next)
            .onSubmit { focus = .repeated }
            PasswordRule(isMet: change.meetsRule)
        }
        PasswordField(
            name: "Repeat password", identifier: "repeat-password", content: .newPassword,
            text: $change.repeated, focus: $focus, value: .repeated
        )
        .submitLabel(.go)
        .onSubmit(save)
    }

    private func save() {
        if let field = change.incomplete {
            focus = field
            return
        }
        let staysSignedIn = change.staysSignedIn
        Task {
            let outcome = await change.save()
            if let outcome {
                dismiss()
                tell(outcome, asWanted: (outcome == .signedIn) == staysSignedIn)
            } else if change.problem == .different {
                focus = .repeated
            } else if !isShown, let problem = change.problem {
                model.outcomes.report(String(localized: FeedbackLine(problem).text))
            }
        }
    }

    private func tell(_ outcome: PasswordChange.Outcome, asWanted: Bool) {
        if asWanted {
            model.outcomes.confirm(String(localized: "Password changed."))
        } else {
            model.outcomes.report(String(localized: "Password changed. Sign in again."))
        }
    }
}
