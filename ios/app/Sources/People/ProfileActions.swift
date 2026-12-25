//! What a profile offers: writing to the person, and their username for someone else.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfileActions: View {
    let account: OpenAccount
    let userId: String
    let username: String
    let canTalk: Bool
    let close: () -> Void

    @Environment(AppModel.self) private var model
    /// Opens the conversation. It ends with the page: whoever went on does not want to land there.
    @State private var opening: Task<Void, Never>?
    @State private var problem: FeedbackLine?
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if canTalk {
                Button(action: talk) {
                    ActionRow(icon: "chat", name: Text("Message @\(username)")) {
                        if opening != nil { ProgressView() }
                    }
                }
                .buttonStyle(.plain)
                .disabled(opening != nil)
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
            .blockRow(isFirst: !canTalk)
            if let problem {
                FeedbackLineView(line: problem, tryAgain: talk)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
            }
        }
        .onDisappear { opening?.cancel() }
        .task(id: isCopied) {
            guard isCopied, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isCopied = false
        }
    }

    private func talk() {
        problem = nil
        opening = Task {
            defer { opening = nil }
            do {
                let channelId = try await model.direct.open(with: userId, from: account.session)
                close()
                model.navigation.open(.conversation(account: account.id, channelId: channelId))
            } catch is CancellationError {
                // The person went on.
            } catch OpeningDirectFailure.refused {
                problem = FeedbackLine(text: "You can’t message them.")
            } catch {
                problem = FeedbackLine(
                    text: "Couldn’t open the conversation.", action: .tryAgain)
            }
        }
    }

    /// Said in the row itself: the pill that says such things elsewhere lies under the panel.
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
