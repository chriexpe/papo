//! What stands over the field while it is about a message: that one is being edited, or answered. An
//! edit hides the reply of the draft, which comes back with it.

import PapoModel
import SwiftUI

struct ComposerSubject: View {
    let composer: Composer
    let account: OpenAccount
    /// Knows the message that is answered. Nil while the conversation opens.
    let window: ConversationWindow?
    let openOriginal: (_ messageId: String) -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if composer.edit != nil {
                HStack(spacing: 4) {
                    SubjectLine(icon: "edit", words: String(localized: "Editing message"))
                        .accessibilityIdentifier("edit-bar")
                    SubjectEnd(name: "Cancel editing") { composer.cancelEditing() }
                        .accessibilityIdentifier("cancel-edit")
                }
            } else if let reply = composer.draft.reply {
                HStack(spacing: 4) {
                    ReplyBar(
                        reply: reply, account: account, window: window,
                        notify: { notifies in
                            composer.reply(
                                to: .init(messageId: reply.messageId, notifiesAuthor: notifies))
                        },
                        open: { openOriginal(reply.messageId) },
                        end: {
                            composer.reply(to: nil)
                            model.outcomes.report(String(localized: "Original message deleted"))
                        }
                    )
                    // Another message starts with nothing known of it.
                    .id(reply.messageId)
                    SubjectEnd(name: "Cancel reply") { composer.reply(to: nil) }
                        .accessibilityIdentifier("cancel-reply")
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
    }
}

/// One line that says what the field is about.
struct SubjectLine: View {
    let icon: String
    let words: String

    @ScaledMetric(relativeTo: .subheadline) private var iconSide: CGFloat = 16

    var body: some View {
        HStack(spacing: 8) {
            Image(decorative: icon).resizable().frame(width: iconSide, height: iconSide)
                .foregroundStyle(Color.papoLink)
            Text(verbatim: words)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.papoMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct SubjectEnd: View {
    let name: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        IconButton("x", name, action: action).foregroundStyle(Color.papoMuted)
    }
}
