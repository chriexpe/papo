//! The token of a webhook that was just made: hidden until somebody wants to read it, and to be copied
//! either way. It never stands in a hidden view, where VoiceOver or a test could find it.

import PapoModel
import SwiftUI

struct WebhookTokenSection: View {
    let token: WebhookToken

    @Environment(AppModel.self) private var model
    @State private var isRevealed = false

    var body: some View {
        Section {
            shown.settingsRow()
            actions.settingsRow()
        } header: {
            Text("Token")
        } footer: {
            Text(
                "Copy it now: it can’t be shown again. Anyone who has it can post as this webhook, so keep it like a password."
            )
        }
    }

    private var shown: some View {
        Group {
            if isRevealed {
                Text(verbatim: token.text)
                    .accessibilityIdentifier("webhook-token")
            } else {
                Text(verbatim: String(repeating: "•", count: 16))
                    .accessibilityLabel("Hidden token")
                    .accessibilityIdentifier("webhook-token-hidden")
            }
        }
        .font(.body.monospaced())
        .frame(maxWidth: .infinity, alignment: .leading)
        .hiddenInAppSwitcher()
    }

    private var actions: some View {
        HStack(spacing: 24) {
            Button(isRevealed ? "Hide" : "Reveal") { isRevealed.toggle() }
                .accessibilityIdentifier("reveal-token")
            Button("Copy") {
                UIPasteboard.general.string = token.text
                model.outcomes.confirm(String(localized: "Copied token"))
            }
            .accessibilityIdentifier("copy-token")
        }
        .frame(minHeight: 44)
        .foregroundStyle(Color.papoLink)
        // Else the whole row of the list would press both.
        .buttonStyle(.borderless)
    }
}
