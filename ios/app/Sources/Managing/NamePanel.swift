//! The panel in which a server, or something on it, gets its name.

import PapoModel
import SwiftUI

struct NamePanel: View {
    let title: LocalizedStringKey
    /// What the field is called.
    let field: LocalizedStringKey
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
        _ title: LocalizedStringKey, field: LocalizedStringKey, name: String, limit: TextLimit,
        identifier: String,
        save: @escaping (String) -> Void
    ) {
        (self.title, self.field, old, self.limit, self.identifier, self.save) =
            (title, field, name, limit, identifier, save)
        _typed = State(initialValue: name)
    }

    var body: some View {
        Panel(title: title) {
            FormColumn {
                FormField(name: field) {
                    isTyping = true
                } input: {
                    TextField(field, text: $typed, prompt: Text(verbatim: ""))
                        .accessibilityLabel(Text(field))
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
