//! What a profile offers: writing to the person, their username for someone else, a recovery link from
//! the owner of the server, and blocking them. What went wrong is said here: the pill that says such
//! things elsewhere lies under the panel.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfileActions: View {
    let account: OpenAccount
    let userId: String
    let username: String
    /// Whether their direct conversation is under the panel already.
    let isTalking: Bool
    let close: () -> Void

    @Environment(AppModel.self) private var model
    @State private var opener = ConversationOpener()
    @State private var blocking = PersonBlocking()
    @State private var isCopied = false

    private var isYou: Bool { userId == account.id.userId }
    private var isBlocked: Bool { account.blocks.contains(userId) }

    var body: some View {
        // The server refuses a message to somebody whom the account blocks.
        let canTalk = !isTalking && !isYou && !isBlocked
        VStack(alignment: .leading, spacing: 0) {
            if canTalk {
                Button(action: talk) {
                    ActionRow(icon: "chat", name: Text("Message @\(username)")) {
                        if opener.person != nil { ProgressView() }
                    }
                }
                .buttonStyle(.plain)
                .disabled(opener.person != nil)
                .accessibilityIdentifier("message-person")
                .blockRow(isLast: false)
            }
            Button(action: copy) {
                ActionRow(
                    icon: isCopied ? "check" : "copy",
                    name: isCopied ? Text("Copied username") : Text("Copy username"))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("copy-username")
            .blockRow(isFirst: !canTalk, isLast: isYou)
            if !isYou {
                RecoveryOfferRow(account: account, userId: userId, username: username, close: close)
                block.blockRow(isFirst: false)
            }
            if let problem = opener.problem {
                line(problem, tryAgain: talk)
            }
            if let failed = blocking.failed, !isSettled(failed) {
                line(FeedbackLine(text: failed.problem, action: .tryAgain)) { perform(failed) }
            }
        }
        .onAppear { blocking.appear() }
        .onDisappear {
            opener.cancel()
            blocking.disappear()
        }
        .task(id: isCopied) {
            guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isCopied = false
        }
    }

    /// Acts at once: it can be taken back in the same place.
    private var block: some View {
        let isChanging = account.blocks.isChanging(userId)
        return Button {
            perform(isBlocked ? .unblock : .block)
        } label: {
            ActionRow(
                icon: "block",
                name: isBlocked
                    ? Text("Unblock").foregroundStyle(Color.papoLink)
                    : Text("Block").foregroundStyle(Color.papoDangerText)
            ) {
                if isChanging { ProgressView() }
            }
        }
        .buttonStyle(.plain)
        .disabled(isChanging)
        .accessibilityIdentifier(isBlocked ? "unblock-person" : "block-person")
    }

    private func line(_ problem: FeedbackLine, tryAgain: @escaping () -> Void) -> some View {
        FeedbackLineView(line: problem, tryAgain: tryAgain)
            .padding(.horizontal, 12)
            .padding(.top, 10)
    }

    private func talk() {
        opener.open(with: userId, of: account, in: model, close: close)
    }

    private func perform(_ step: BlockingStep) {
        // Nobody wants to land in the conversation with whom they just blocked.
        opener.cancel()
        blocking.perform(step, on: userId, by: account, in: model)
    }

    /// Whether it is so by now. The server may have taken what it did not answer, and tell so later.
    private func isSettled(_ step: BlockingStep) -> Bool {
        switch step {
        case .block: isBlocked
        case .unblock: !isBlocked
        case .reopen: false
        }
    }

    private func copy() {
        UIPasteboard.general.string = username
        isCopied = true
        speak(String(localized: "Copied username"))
    }
}

/// One thing that a profile offers, on the ground of a `blockRow`.
struct ActionRow<End: View>: View {
    let icon: String
    let name: Text
    @ViewBuilder let end: End

    init(icon: String, name: Text, @ViewBuilder end: () -> End = { EmptyView() }) {
        self.icon = icon
        self.name = name
        self.end = end()
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(decorative: icon).foregroundStyle(Color.papoMuted)
            name.fontWeight(.medium)
            Spacer(minLength: 0)
            end
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 50)
        .contentShape(.rect)
    }
}
