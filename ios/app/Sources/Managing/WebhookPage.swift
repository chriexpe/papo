//! One webhook: the name and the picture that its messages show, where it posts, and taking it back.
//! Right after it was made also its token.

import PapoFFI
import PapoModel
import SwiftUI

struct WebhookPage: View {
    let id: String
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var saving = ChangeSaving<WebhookChange>()
    @State private var picking = PicturePicking()
    @State private var panel: Panel?
    /// Nowhere else, so that it is gone with the page.
    @State private var token: WebhookToken?
    @State private var hasPicture = false

    private enum Panel: Identifiable {
        case name, revoking

        var id: Self { self }
    }

    private var webhooks: ServerWebhooks { account.webhooks }
    private var webhook: FfiWebhook? { webhooks[id] }
    private var name: String {
        webhook.map(account.shownName(of:)) ?? String(localized: "Webhook")
    }
    private var picture: FfiMediaSource { .webhookAvatar(webhook: id) }

    var body: some View {
        SettingsPage(name: name) {
            if let token { WebhookTokenSection(token: token) }
            Section {
                nameRow
                pictureRow
            }
            Section {
                channelRow
                addressRow
            } footer: {
                Text(
                    "Other apps send their messages to this address, with the token as “Authorization: Bearer”."
                )
            }
            Section { revokeRow }
        }
        .refreshable { await webhooks.read() }
        .task { if webhooks.reading != .read { await webhooks.readFromTheStart() } }
        .task(id: account.pictureChanges.revision(of: picture)) { await lookForPicture() }
        .onAppear {
            saving.appear()
            token = token ?? webhooks.takeToken(of: id)
        }
        .onDisappear { saving.disappear() }
        .picksPictures(with: picking, for: account)
        .sheet(item: $panel) { panel in view(panel) }
        .onChange(of: webhooks.isGone(id), initial: true) { _, isGone in
            if isGone { dismiss() }
        }
    }

    @ViewBuilder private func view(_ panel: Panel) -> some View {
        switch panel {
        case .name:
            WebhookNamePanel(
                shown: webhook?.displayName ?? "", original: webhook?.name ?? ""
            ) { save(.name($0)) }
        case .revoking:
            Confirmation(
                question: String(localized: "Revoke \(name)?"),
                detail: String(
                    localized:
                        "Its token stops working at once. Its messages stay. This can’t be undone."),
                action: "Revoke"
            ) { save(.revoke) }
        }
    }

    private func save(_ step: WebhookChange.Step) {
        saving.save(WebhookChange(step, of: id), of: account, in: model)
    }

    private func isChanging(_ aspect: WebhookChange.Aspect) -> Bool {
        webhooks.isChanging(.init(aspect, of: id))
    }

    // MARK: - Rows

    private func row(
        _ aspect: WebhookChange.Aspect, @ViewBuilder control: () -> some View
    ) -> some View {
        ChangeRow(
            part: .init(aspect, of: id), saving: saving, account: account, control: control
        )
        // Nobody can change what they have not seen.
        .disabled(isChanging(aspect) || webhook == nil)
        .settingsRow()
    }

    private var nameRow: some View {
        row(.name) {
            Button {
                panel = .name
            } label: {
                ChangeRowLabel(
                    name: String(localized: "Name"), line: name, icon: "edit",
                    isChanging: isChanging(.name))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("webhook-name-row")
        }
    }

    private var pictureRow: some View {
        row(.picture) {
            Menu {
                PictureSources(picking: picking, use: use)
                if hasPicture {
                    Section {
                        // At once: it is undone the way it was done.
                        Button(role: .destructive) {
                            save(.noPicture)
                        } label: {
                            Label("Remove picture", image: "trash")
                        }
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    Tile(name: name, size: 36, picture: picture, account: account)
                    ChangeRowLabel(
                        name: String(localized: "Picture"),
                        line: String(localized: "Beside its messages"), icon: "edit",
                        isChanging: isChanging(.picture))
                }
            }
            // The words of a menu's button are drawn as a link.
            .tint(.primary)
            .accessibilityIdentifier("webhook-picture-row")
        }
    }

    private var channelRow: some View {
        SettingsLabel(
            account.channelName(ofId: webhook?.channelId) ?? String(localized: "Channel"),
            line: String(localized: "A webhook stays in the channel it was made for.")
        )
        .accessibilityElement(children: .combine)
        .settingsRow()
        .accessibilityIdentifier("webhook-channel-row")
    }

    @ViewBuilder private var addressRow: some View {
        let server = model.face(of: account.id)?.server.address
        if let address = server.flatMap({ webhook?.address(on: $0) }) {
            Button {
                UIPasteboard.general.string = address
                model.outcomes.confirm(String(localized: "Copied address"))
            } label: {
                ChangeRowLabel(
                    name: String(localized: "Address"), line: address, icon: "copy",
                    isChanging: false)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Copies it")
            .settingsRow()
            .accessibilityIdentifier("webhook-address")
        }
    }

    private var revokeRow: some View {
        row(.existence) {
            Button {
                panel = .revoking
            } label: {
                HStack {
                    Text("Revoke webhook").foregroundStyle(Color.papoDangerText)
                    Spacer(minLength: 0)
                    if isChanging(.existence) { ProgressView() }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("revoke-webhook")
        }
    }

    // MARK: - Picture

    private var use: PictureUse {
        PictureUse(
            name: String(localized: "Webhook picture"), shape: 1, cornerRadius: Tile.cornerRadius,
            save: { save(.picture($0.file, $0.crop)) })
    }

    /// The list of webhooks does not say which of them have one.
    private func lookForPicture() async {
        let found = try? await account.session.pictureData(picture)
        if !Task.isCancelled { hasPicture = found != nil }
    }
}
