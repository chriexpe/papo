//! Username and password, for signing in and for creating an account. What they need to hold is
//! `AccountEntry`'s; sending them is the form's.

import PapoModel
import SwiftUI

struct AccountFields: View {
    @Binding var entry: AccountEntry
    let focus: FocusState<AccountEntry.Field?>.Binding
    /// The text was changed, which makes the last problem old.
    let changed: () -> Void
    let submit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            FormField(name: "Username") {
                focus.wrappedValue = .username
            } input: {
                TextField("Username", text: $entry.username, prompt: Text(verbatim: ""))
                    .accessibilityLabel(Text("Username"))
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused(focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus.wrappedValue = .password }
                    .accessibilityIdentifier("username")
            }
            VStack(alignment: .leading, spacing: 8) {
                PasswordField(
                    name: "Password", identifier: "password",
                    content: entry.isNew ? .newPassword : .password, text: $entry.password,
                    focus: focus, value: .password
                )
                .submitLabel(.go)
                .onSubmit(submit)
                if entry.isNew { PasswordRule(isMet: entry.meetsPasswordRule) }
            }
        }
        .onChange(of: [entry.username, entry.password]) {
            entry.keepToLimits()
            changed()
        }
    }
}

/// What a new password has to hold, under its field.
struct PasswordRule: View {
    let isMet: Bool

    @ScaledMetric(relativeTo: .footnote) private var checkSize = 16.0

    var body: some View {
        HStack(spacing: 6) {
            if isMet {
                Image(decorative: "check").resizable().scaledToFit().frame(
                    width: checkSize, height: checkSize)
            }
            Text("8+ characters, an uppercase letter and a symbol")
        }
        .font(.footnote)
        .foregroundStyle(isMet ? Color.papoSuccessText : .papoMuted)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isMet ? "Met" : "Not met yet")
    }
}
