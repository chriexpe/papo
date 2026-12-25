//! The panel in which one text about oneself is written. It closes with Save; the row it came from
//! says what becomes of it.

import PapoModel
import SwiftUI

struct ProfileTextPanel: View {
    let account: OpenAccount
    /// Gets the text without the blanks around it.
    let save: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var entry: ProfileTextEntry
    @FocusState private var isTyping: Bool

    init(entry: ProfileTextEntry, account: OpenAccount, save: @escaping (String) -> Void) {
        self.account = account
        self.save = save
        _entry = State(initialValue: entry)
    }

    var body: some View {
        // The keyboard is up at once, and leaves no room in a lower one.
        Panel(title: Text(verbatim: entry.text.setting.name), detents: [.large]) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    field
                    count
                    if entry.text == .typingPhrase { sample.padding(.top, 16) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: apply)
                        .accessibilityLabel("Save")
                        .accessibilityIdentifier("save-text")
                }
            }
        }
        .onAppear { isTyping = true }
        .onChange(of: entry.typed) { entry.keepToLimit() }
    }

    private var ownName: String { account.people.shownName(of: account.id.userId) }

    private func apply() {
        save(entry.words)
        dismiss()
    }

    private var field: some View {
        Group {
            if entry.text == .about {
                input(axis: .vertical).lineLimit(5...)
            } else {
                input(axis: .horizontal).submitLabel(.done).onSubmit(apply)
            }
        }
        .textInputAutocapitalization(capitals)
        // A name is no mistake.
        .autocorrectionDisabled(entry.text == .displayName)
        .focused($isTyping)
        .accessibilityIdentifier("profile-text")
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 50)
        .background(Color.papoTile.opacity(0.6), in: .rect(cornerRadius: 24, style: .continuous))
        .contentShape(.rect(cornerRadius: 24, style: .continuous))
        // The text itself is lower than a finger needs.
        .onTapGesture { isTyping = true }
    }

    private func input(axis: Axis) -> some View {
        TextField(text: $entry.typed, prompt: Text(verbatim: prompt), axis: axis) {
            Text(verbatim: entry.text.setting.name)
        }
    }

    private var capitals: TextInputAutocapitalization {
        switch entry.text {
        case .displayName: .words
        case .statusMessage, .about: .sentences
        // It goes on after the name.
        case .typingPhrase: .never
        }
    }

    /// What is there without a text, or what to write.
    private var prompt: String {
        switch entry.text {
        case .displayName: account.people[account.id.userId]?.username ?? ""
        case .about: ""
        case .statusMessage: String(localized: "Leave a status…")
        case .typingPhrase: String(localized: "is typing…")
        }
    }

    private var count: some View {
        Text(verbatim: "\(entry.count)/\(entry.text.limit.most)")
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Color.papoMuted)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("\(entry.count) of \(entry.text.limit.most) characters")
            .accessibilityIdentifier("profile-text-count")
    }

    private var sample: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("When you type")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .padding(.horizontal, 16)
            TypingPill(line: TypingLine(name: ownName, phrase: entry.words))
                .padding(.horizontal, 8)
        }
    }
}
