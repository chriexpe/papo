//! Deleting a message from its conversation: the question, which shows the message, and handing it to
//! the outbox on a yes.

import PapoModel
import SwiftUI

extension View {
    /// Asks as soon as there is a message in `question`.
    func messageDeletion(
        _ question: Binding<MessageRow?>, in channelId: String, of account: OpenAccount
    ) -> some View {
        modifier(MessageDeletion(question: question, channelId: channelId, account: account))
    }
}

private struct MessageDeletion: ViewModifier {
    @Binding var question: MessageRow?
    let channelId: String
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.sheet(item: $question) { message in
            Confirmation(
                question: String(localized: "Delete this message?"),
                detail: String(
                    localized: "This removes the message for everyone. You can’t undo it."),
                action: "Delete"
            ) {
                delete(message)
            } subject: {
                MessageToLose(message: message, account: account)
            }
        }
    }

    private func delete(_ message: MessageRow) {
        let composer = try? account.composers.composer(for: channelId)
        if composer?.edit?.messageId == message.id { composer?.cancelEditing() }
        Task {
            do {
                try await account.session.delete(messageId: message.id, channelId: channelId)
            } catch {
                model.outcomes.report(String(localized: "Couldn’t delete the message."))
            }
        }
    }
}

/// The message to look at once more. Nothing in it can be tapped, and VoiceOver reads it as one. A
/// long one scrolls by itself, so that the buttons stay in view.
private struct MessageToLose: View {
    let message: MessageRow
    let account: OpenAccount

    @State private var height: CGFloat = 0

    private static let mostHeight: CGFloat = 240

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ScrollView {
            MessageRowView(row: message, continuesGroup: false, account: account, actions: nil)
                .environment(\.playsVideos, false)
                .padding(.vertical, 6)
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: spoken))
                .accessibilityIdentifier("message-to-delete")
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    self.height = height
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, Self.mostHeight))
        .background(Color.papoRow, in: shape)
        .clipShape(shape)
        // The panel centres its own words.
        .multilineTextAlignment(.leading)
        .tint(.papoLink)
    }

    private var spoken: String {
        let author = account.people.author(of: message).shownName
        let words = message.snippet?.words(among: account.people)
        return [author, words].compactMap(\.self).joined(separator: ", ")
    }
}
