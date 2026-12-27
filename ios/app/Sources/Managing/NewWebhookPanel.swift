//! The panel in which a webhook is made. It waits for the server, because the new webhook's page is
//! where its token shows, once. When somebody closes it before that, the token waits on that page.

import PapoFFI
import PapoModel
import SwiftUI

struct NewWebhookPanel: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var channelId: String?
    @State private var isBusy = false
    @State private var problem: FeedbackLine?
    @State private var isShown = false
    @FocusState private var isTyping: Bool

    var body: some View {
        Panel(title: "Create webhook") {
            FormColumn {
                FormField(name: "Webhook name") {
                    isTyping = true
                } input: {
                    TextField("Webhook name", text: $name, prompt: Text(verbatim: ""))
                        .accessibilityLabel(Text("Webhook name"))
                        .textInputAutocapitalization(.words)
                        // A name is no mistake.
                        .autocorrectionDisabled()
                        .focused($isTyping)
                        .submitLabel(.done)
                        .accessibilityIdentifier("webhook-name")
                }
                channel
                if let problem { FeedbackLineView(line: problem) }
                MainButton(name: "Create webhook", isBusy: isBusy, action: create)
                    .accessibilityIdentifier("save-webhook")
            }
            .disabled(isBusy)
        }
        .onAppear {
            isShown = true
            isTyping = true
            channelId = channelId ?? account.messageChannels.first?.id
        }
        .onDisappear { isShown = false }
        .onChange(of: name) { name = name.limited(to: .webhookName) }
    }

    private var channel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(selection: $channelId) {
                ForEach(account.messageChannels, id: \.id) { channel in
                    Text(verbatim: channel.markedName).tag(channel.id as String?)
                }
            } label: {
                Text("Channel")
            }
            // A picker outside a list leaves out its name.
            .labeledInRow("Channel")
            .accessibilityIdentifier("webhook-channel")
            Text("A webhook stays in the channel it was made for.")
                .font(.footnote)
                .foregroundStyle(Color.papoMuted)
                .padding(.horizontal, 16)
        }
    }

    private func create() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            isTyping = true
            return
        }
        guard let channelId, !isBusy else { return }
        problem = nil
        isBusy = true
        isTyping = false
        Task {
            defer { isBusy = false }
            do {
                let id = try await account.webhooks.create(name: name, channelId: channelId)
                speak(String(localized: "Webhook created"))
                guard isShown else { return }
                dismiss()
                model.navigation.open(.webhook(id: id, account: account.id))
            } catch {
                fail(with: FeedbackLine(text: Self.words(for: error)))
            }
        }
    }

    private func fail(with line: FeedbackLine) {
        if isShown { problem = line } else { model.outcomes.report(String(localized: line.text)) }
    }

    private static func words(for error: any Error) -> LocalizedStringResource {
        // Nobody has the token of one that was made without an answer.
        if case FfiOperationError.Unknown = error {
            return
                "The server didn’t answer. If the webhook is in the list, revoke it and make another one."
        }
        return "Couldn’t create the webhook."
    }
}

extension View {
    /// A menu as a field of a form: what it is about stands before it.
    fileprivate func labeledInRow(_ name: LocalizedStringKey) -> some View {
        HStack {
            Text(name).accessibilityHidden(true)
            Spacer(minLength: 0)
            pickerStyle(.menu)
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .frame(minHeight: 50)
        .background(Color.papoField, in: .rect(cornerRadius: 25, style: .continuous))
    }
}
