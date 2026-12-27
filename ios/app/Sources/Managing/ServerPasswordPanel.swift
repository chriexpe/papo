//! The panel in which a server gets its password.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerPasswordPanel: View {
    let server: String
    let save: (String) -> Void

    private enum Field { case password, repeated }

    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var repeated = ""
    /// The two were not the same when they should have been saved.
    @State private var differ = false
    @FocusState private var focus: Field?

    var body: some View {
        Panel(title: "Server password") {
            FormColumn {
                Text(
                    "Saving signs everyone on \(server) out, you too. Everyone signs in again with this password."
                )
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                fields
                if differ {
                    FeedbackLineView(line: FeedbackLine(text: "The passwords don’t match.")) {}
                }
                MainButton(name: "Save", isBusy: false, action: apply)
                    .accessibilityIdentifier("save-server-password")
            }
        }
        .onAppear { focus = .password }
        .onChange(of: [password, repeated]) {
            password = password.limited(to: .password)
            repeated = repeated.limited(to: .password)
            differ = false
        }
    }

    // Not `newPassword`: iOS would offer one that nobody could tell the others.
    @ViewBuilder private var fields: some View {
        VStack(alignment: .leading, spacing: 8) {
            PasswordField(
                name: "Server password", identifier: "server-new-password", content: .password,
                text: $password, focus: $focus, value: .password
            )
            .submitLabel(.next)
            .onSubmit { focus = .repeated }
            PasswordRule(isMet: newPasswordRulesMet(password: password))
        }
        PasswordField(
            name: "Repeat password", identifier: "server-repeat-password", content: .password,
            text: $repeated, focus: $focus, value: .repeated
        )
        .submitLabel(.go)
        .onSubmit(apply)
    }

    private func apply() {
        guard newPasswordRulesMet(password: password) else {
            focus = .password
            return
        }
        guard repeated == password else {
            differ = true
            focus = .repeated
            return
        }
        save(password)
        dismiss()
    }
}
