//! What a profile offers: writing to the person, their username for someone else, and blocking them.
//! What went wrong is said here: the pill that says such things elsewhere lies under the panel.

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
    /// The change of the block that did not go through: true for blocking, false for the way back.
    @State private var failedBlock: Bool?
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
            if !isYou { block.blockRow(isFirst: false) }
            if let problem = opener.problem {
                line(problem, tryAgain: talk)
            }
            // The server may have taken it all the same, and told so later.
            if let failedBlock, failedBlock != isBlocked {
                let problem = FeedbackLine(
                    text: failedBlock ? "Couldn’t block them." : "Couldn’t unblock them.",
                    action: .tryAgain)
                line(problem) { setBlocked(failedBlock) }
            }
        }
        .onDisappear { opener.cancel() }
        .task(id: isCopied) {
            guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isCopied = false
        }
    }

    /// Acts at once: it can be taken back in the same place.
    private var block: some View {
        let isChanging = account.blocks.isChanging(userId)
        return Button {
            setBlocked(!isBlocked)
        } label: {
            ActionRow(
                icon: "block",
                name: isBlocked
                    ? Text("Unblock").foregroundStyle(Color.papoLink) : Text("Block")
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

    /// Goes on when the panel closes: the person decided it.
    private func setBlocked(_ blocks: Bool) {
        failedBlock = nil
        Task {
            do {
                try await model.direct.setBlocked(blocks, userId, by: account)
            } catch {
                failedBlock = blocks
            }
        }
    }

    private func copy() {
        UIPasteboard.general.string = username
        isCopied = true
        speak(String(localized: "Copied username"))
    }
}

private struct ActionRow<End: View>: View {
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
