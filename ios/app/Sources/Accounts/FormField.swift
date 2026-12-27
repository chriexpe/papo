//! A text field of the account forms with its name above it, and those for addresses and passwords.

import SwiftUI

/// `input` says the name itself, as its `accessibilityLabel`: a text field gives VoiceOver its prompt in
/// place of its title, and these have none.
struct FormField<Input: View>: View {
    let name: LocalizedStringKey
    /// The text itself is lower than a finger needs, so a tap beside it counts too.
    let focus: () -> Void
    @ViewBuilder let input: Input

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .padding(.horizontal, 16)
                // The field says it.
                .accessibilityHidden(true)
            HStack(spacing: 8) { input }
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
                .background(Color.papoField, in: .capsule)
                .contentShape(.capsule)
                .onTapGesture(perform: focus)
        }
    }
}

extension View {
    /// How an address is typed: nothing capitalises it or corrects it.
    func typesAddress() -> some View {
        textContentType(.URL)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }
}

/// Hidden text that can be shown. `focus` holds `value` while it is typed in.
struct PasswordField<Value: Hashable>: View {
    let name: LocalizedStringKey
    let identifier: String
    let content: UITextContentType
    @Binding var text: String
    let focus: FocusState<Value?>.Binding
    let value: Value

    @State private var isShown = false

    var body: some View {
        FormField(name: name) {
            focus.wrappedValue = value
        } input: {
            Group {
                if isShown {
                    TextField(name, text: $text, prompt: Text(verbatim: ""))
                        .accessibilityLabel(Text(name))
                        .hiddenInAppSwitcher()
                } else {
                    SecureField(name, text: $text, prompt: Text(verbatim: ""))
                        .accessibilityLabel(Text(name))
                }
            }
            .textContentType(content)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused(focus, equals: value)
            .accessibilityIdentifier(identifier)
            LinkButton(name: isShown ? "Hide" : "Show", action: toggle)
                .accessibilityLabel(isShown ? "Hide password" : "Show password")
                .accessibilityIdentifier("\(identifier)-shown")
        }
    }

    private func toggle() {
        let isTyping = focus.wrappedValue == value
        isShown.toggle()
        guard isTyping else { return }
        // Another kind of field takes the place of this one, and the keyboard goes with it.
        Task { focus.wrappedValue = value }
    }
}
