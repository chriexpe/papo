//! The panels in which a channel or category gets its name and its topic, and a new channel its type and
//! category too.

import PapoFFI
import PapoModel
import SwiftUI

/// For a channel or category that is there, and for a new category.
struct ChannelNamePanel: View {
    let kind: FfiChannelKind
    /// Nil for something new.
    let old: String?
    /// The names of all others on the server.
    let others: [String]
    let save: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var entry: ChannelNameEntry
    @FocusState private var isTyping: Bool

    init(
        kind: FfiChannelKind, old: String? = nil, others: [String],
        save: @escaping (String) -> Void
    ) {
        (self.kind, self.old, self.others, self.save) = (kind, old, others, save)
        _entry = State(initialValue: ChannelNameEntry(old ?? ""))
    }

    var body: some View {
        Panel(title: title) {
            FormColumn {
                ChannelNameField(kind: kind, entry: $entry, isTyping: $isTyping, submit: apply)
                MainButton(name: old == nil ? "Create" : "Save", isBusy: false, action: apply)
                    .accessibilityIdentifier("save-channel")
            }
        }
        .onAppear { isTyping = true }
    }

    private var title: LocalizedStringKey {
        switch (kind, old) {
        case (.category, nil): "New category"
        case (.category, .some): "Category name"
        default: "Channel name"
        }
    }

    private func apply() {
        guard let name = entry.accept(beside: others) else {
            isTyping = true
            return
        }
        if name != old { save(name) }
        dismiss()
    }
}

struct NewChannelPanel: View {
    /// Those that the channel can go into.
    let categories: [FfiChannelItem]
    /// The names of all others on the server.
    let others: [String]
    let create: (NewChannel) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var entry = ChannelNameEntry()
    @State private var kind = FfiChannelKind.text
    @State private var categoryId: String?
    @FocusState private var isTyping: Bool

    var body: some View {
        Panel(title: "New channel") {
            FormColumn {
                ChannelNameField(kind: kind, entry: $entry, isTyping: $isTyping, submit: apply)
                choice("Type", identifier: "channel-type", selection: $kind) {
                    ForEach([FfiChannelKind.text, .voice], id: \.self) { kind in
                        Text(verbatim: kind.name).tag(kind)
                    }
                }
                if !categories.isEmpty {
                    choice("Category", identifier: "channel-category", selection: $categoryId) {
                        CategoryChoices(categories: categories)
                    }
                }
                MainButton(name: "Create", isBusy: false, action: apply)
                    .accessibilityIdentifier("save-channel")
            }
        }
        .onAppear { isTyping = true }
    }

    private func choice<Value: Hashable>(
        _ name: LocalizedStringKey, identifier: String, selection: Binding<Value>,
        @ViewBuilder choices: () -> some View
    ) -> some View {
        FormField(name: name) {
        } input: {
            Picker(name, selection: selection, content: choices)
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(identifier)
        }
    }

    private func apply() {
        guard let name = entry.accept(beside: others) else {
            isTyping = true
            return
        }
        // Somebody may have deleted the category meanwhile.
        let isThere = categories.contains { $0.id == categoryId }
        create(NewChannel(name: name, kind: kind, categoryId: isThere ? categoryId : nil))
        dismiss()
    }
}

/// No category, and each that there is.
struct CategoryChoices: View {
    let categories: [FfiChannelItem]

    var body: some View {
        Text("None").tag(String?.none)
        ForEach(categories, id: \.id) { category in
            Text(verbatim: category.shownName).tag(String?.some(category.id))
        }
    }
}

struct ChannelTopicPanel: View {
    /// Gets the topic without the blanks around it, or nothing for a channel without one.
    let save: (String) -> Void
    private let old: String

    @Environment(\.dismiss) private var dismiss
    @State private var typed: String
    @FocusState private var isTyping: Bool

    init(topic: String, save: @escaping (String) -> Void) {
        (old, self.save) = (topic, save)
        _typed = State(initialValue: topic)
    }

    var body: some View {
        Panel(title: "Topic") {
            FormColumn {
                VStack(spacing: 8) {
                    TextField(text: $typed, prompt: Text(verbatim: ""), axis: .vertical) {
                        Text("Topic")
                    }
                    .accessibilityLabel(Text("Topic"))
                    .lineLimit(3...)
                    .textInputAutocapitalization(.sentences)
                    .focused($isTyping)
                    .accessibilityIdentifier("channel-topic")
                    .longTextField { isTyping = true }
                    TextCount(count: typed.unicodeScalars.count, limit: .channelTopic)
                }
                MainButton(name: "Save", isBusy: false, action: apply)
                    .accessibilityIdentifier("save-channel")
            }
        }
        .onAppear { isTyping = true }
        .onChange(of: typed) { typed = typed.limited(to: .channelTopic) }
    }

    private func apply() {
        let topic = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if topic != old { save(topic) }
        dismiss()
    }
}

private struct ChannelNameField: View {
    let kind: FfiChannelKind
    @Binding var entry: ChannelNameEntry
    let isTyping: FocusState<Bool>.Binding
    let submit: () -> Void

    private var name: LocalizedStringKey { kind == .category ? "Category name" : "Channel name" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FormField(name: name) {
                isTyping.wrappedValue = true
            } input: {
                TextField(name, text: $entry.typed, prompt: Text(verbatim: ""))
                    .accessibilityLabel(Text(name))
                    // A name is no mistake.
                    .autocorrectionDisabled()
                    .focused(isTyping)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .accessibilityIdentifier("channel-name")
            }
            if entry.isTaken {
                FeedbackLineView(line: FeedbackLine(text: .nameTaken)).padding(.horizontal, 16)
            }
        }
        .onChange(of: entry.typed) { entry.keepToLimit() }
    }
}
