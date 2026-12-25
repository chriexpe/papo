//! "Generate recovery link" on somebody's profile, for whoever may make one, and the page behind it in
//! the same panel: it says what the link does, makes it when the person agrees, and shows it.

import PapoModel
import SwiftUI

/// Shows nothing to everybody else.
struct RecoveryOfferRow: View {
    let account: OpenAccount
    let username: String
    /// Closes the panel. Inside of it `dismiss` leads only one page back.
    let close: () -> Void

    @Environment(AppModel.self) private var model
    @State private var offer: RecoveryOffer
    @State private var isOpen = false

    init(account: OpenAccount, userId: String, username: String, close: @escaping () -> Void) {
        self.account = account
        self.username = username
        self.close = close
        _offer = State(initialValue: RecoveryOffer(session: account.session, userId: userId))
    }

    var body: some View {
        // Follows also while it shows nothing.
        VStack(spacing: 0) {
            if offer.isAllowed {
                Button {
                    isOpen = true
                } label: {
                    ActionRow(icon: "link", name: Text("Generate recovery link"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("offer-recovery")
                .blockRow(isFirst: false, isLast: false)
            }
        }
        .task { await model.keepFollowing { try await offer.follow() } }
        .navigationDestination(isPresented: $isOpen) {
            RecoveryOfferPage(
                offer: offer, username: username, server: model.serverName(of: account.id) ?? "",
                close: close)
        }
    }
}

private struct RecoveryOfferPage: View {
    let offer: RecoveryOffer
    let username: String
    let server: String
    let close: () -> Void

    @Environment(\.scenePhase) private var phase
    @State private var isCopied = false

    var body: some View {
        FormColumn {
            if let link = offer.link { made(link) } else { question }
        }
        .navigationTitle("Recovery link")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { PanelCloseButton(close: close) }
        }
    }

    @ViewBuilder private var question: some View {
        Text("Generate a recovery link for @\(username)?")
            .font(.headline)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
        note(Text("Whoever has the link can set a new password for @\(username) on \(server)."))
        note(Text("A link that you made before stops working."))
        if let problem = offer.problem {
            FeedbackLineView(line: FeedbackLine(problem), tryAgain: make)
        }
        MainButton(
            name: offer.isBusy ? "Generating…" : "Generate link", isBusy: offer.isBusy, action: make
        )
        .accessibilityIdentifier("generate-link")
    }

    @ViewBuilder private func made(_ link: RecoveryOffer.Link) -> some View {
        note(Text("Give this link to @\(username) only. It works once."))
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: link.address)
                .font(.footnote.monospaced())
                // iOS keeps a picture of the app for its switcher.
                .opacity(phase == .active ? 1 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.papoTile, in: .rect(cornerRadius: 18, style: .continuous))
                // Nobody wants to hear all of its letters, or others to.
                .accessibilityLabel("Recovery link for @\(username)")
                .accessibilityIdentifier("made-link")
            if let end = link.end {
                Text("Expires \(end.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
                    .padding(.horizontal, 16)
            }
        }
        MainButton(name: isCopied ? "Link copied" : "Copy link", isBusy: false) { copy(link) }
            .accessibilityIdentifier("copy-link")
            .task(id: isCopied) {
                guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                isCopied = false
            }
    }

    private func note(_ words: Text) -> some View {
        words
            .font(.subheadline)
            .foregroundStyle(Color.papoMuted)
            .multilineTextAlignment(.center)
    }

    private func make() {
        Task {
            await offer.make()
            if offer.link != nil { speak(String(localized: "The link is ready.")) }
        }
    }

    private func copy(_ link: RecoveryOffer.Link) {
        UIPasteboard.general.string = link.address
        isCopied = true
        speak(String(localized: "Link copied"))
    }
}
