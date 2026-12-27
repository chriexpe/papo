//! The panel in which a server, or something on it, gets its name.

import PapoModel
import SwiftUI

struct NamePanel: View {
    let title: LocalizedStringKey
    let limit: TextLimit
    /// For the tests. The button that saves adds a word before it.
    let identifier: String
    /// Gets the name without the blanks around it.
    let save: (String) -> Void
    private let old: String

    @Environment(\.dismiss) private var dismiss
    @State private var typed: String
    @FocusState private var isTyping: Bool

    /// `name` is empty for what has none yet.
    init(
        _ title: LocalizedStringKey, name: String, limit: TextLimit, identifier: String,
        save: @escaping (String) -> Void
    ) {
        (self.title, old, self.limit, self.identifier, self.save) =
            (title, name, limit, identifier, save)
        _typed = State(initialValue: name)
    }

    var body: some View {
        Panel(title: title) {
            FormColumn {
                FormField(name: title) {
                    isTyping = true
                } input: {
                    TextField(title, text: $typed, prompt: Text(verbatim: ""))
                        .textInputAutocapitalization(.words)
                        // A name is no mistake.
                        .autocorrectionDisabled()
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit(apply)
                        .accessibilityIdentifier(identifier)
                }
                MainButton(name: "Save", isBusy: false, action: apply)
                    .accessibilityIdentifier("save-" + identifier)
            }
        }
        .onAppear { isTyping = true }
        .onChange(of: typed) { typed = typed.limited(to: limit) }
    }

    private func apply() {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        // It has to be called something.
        guard !name.isEmpty else {
            isTyping = true
            return
        }
        if name != old { save(name) }
        dismiss()
    }
}
