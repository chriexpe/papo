//! The webhooks of a server, and the way to a new one.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerWebhooksPage: View {
    let account: OpenAccount

    @State private var isCreating = false

    private var webhooks: ServerWebhooks { account.webhooks }

    var body: some View {
        SettingsPage(name: ManagingPage.webhooks.name) {
            // Every webhook posts in some channel.
            if !account.messageChannels.isEmpty { creation }
            Section {
                ForEach(webhooks.all, id: \.id) { webhook in row(webhook) }
                if webhooks.all.isEmpty { nothing.settingsRow() }
            }
        }
        .refreshable { await webhooks.read() }
        // Again once there is a connection, and whenever somebody comes back: the server tells nobody
        // of a webhook that another person made or revoked.
        .task(id: account.facts.connection == .online) { await webhooks.readFromTheStart() }
        .sheet(isPresented: $isCreating) { NewWebhookPanel(account: account) }
    }

    private var creation: some View {
        Section {
            Button {
                isCreating = true
            } label: {
                ChangeRowLabel(
                    name: String(localized: "Create webhook"), line: nil, icon: "plus",
                    isChanging: false)
            }
            .buttonStyle(.plain)
            .settingsRow()
            .accessibilityIdentifier("create-webhook")
        } footer: {
            Text("With a webhook another app can post in a channel.")
        }
    }

    @ViewBuilder private func row(_ webhook: FfiWebhook) -> some View {
        if let id = webhook.id {
            NavigationLink(value: Page.webhook(id: id, account: account.id)) {
                HStack(spacing: 12) {
                    Tile(
                        name: account.shownName(of: webhook), size: 36,
                        picture: .webhookAvatar(webhook: id), account: account)
                    SettingsLabel(
                        account.shownName(of: webhook),
                        line: account.channelName(ofId: webhook.channelId))
                }
            }
            .settingsRow()
            .accessibilityIdentifier("webhook")
        }
    }

    @ViewBuilder private var nothing: some View {
        switch webhooks.reading {
        case .unread:
            ProgressView().frame(maxWidth: .infinity)
        case .failed:
            FeedbackLineView(
                line: FeedbackLine(text: "Couldn’t load the webhooks.", action: .tryAgain)
            ) { Task { await webhooks.readFromTheStart() } }
            .buttonStyle(.borderless)
        case .read:
            Text("No webhooks")
                .foregroundStyle(Color.papoMuted)
                .accessibilityIdentifier("no-webhooks")
        }
    }
}
