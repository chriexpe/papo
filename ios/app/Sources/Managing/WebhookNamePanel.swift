//! The panel in which a webhook gets the name that its messages show.

import PapoModel
import SwiftUI

struct WebhookNamePanel: View {
    /// The one that it was made with. It shows when it has no other.
    let original: String
    /// Gets the name without the blanks around it. Empty for the original one.
    let save: (String) -> Void
    private let old: String

    @Environment(\.dismiss) private var dismiss
    @State private var typed: String
    @FocusState private var isTyping: Bool

    init(shown: String, original: String, save: @escaping (String) -> Void) {
        (old, self.original, self.save) = (shown, original, save)
        _typed = State(initialValue: shown)
    }

    var body: some View {
        Panel(title: "Webhook name") {
            FormColumn {
                FormField(name: "Webhook name") {
                    isTyping = true
                } input: {
                    TextField("Webhook name", text: $typed, prompt: Text(verbatim: original))
                        .accessibilityLabel(Text("Webhook name"))
                        .textInputAutocapitalization(.words)
                        // A name is no mistake.
                        .autocorrectionDisabled()
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit(apply)
                        .accessibilityIdentifier("webhook-shown-name")
                }
                Text("Its messages show this name. Leave it empty for “\(original)”.")
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MainButton(name: "Save", isBusy: false, action: apply)
                    .accessibilityIdentifier("save-webhook-name")
            }
        }
        .onAppear { isTyping = true }
        .onChange(of: typed) { typed = typed.limited(to: .webhookDisplayName) }
    }

    private func apply() {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if name != old { save(name) }
        dismiss()
    }
}
