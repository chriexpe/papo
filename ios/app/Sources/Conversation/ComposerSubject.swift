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

    var body: some View {
        Group {
            if composer.edit != nil {
                HStack(spacing: 4) {
                    SubjectLine(icon: "edit", words: String(localized: "Editing message"))
                        .accessibilityIdentifier("edit-bar")
                    SubjectEnd(name: "Cancel editing") { composer.cancelEditing() }
                        .accessibilityIdentifier("cancel-edit")
                }
                .task(id: SubjectLookup(window)) {
                    if let window { await composer.checkEdited(in: window) }
                }
            } else if let reply = composer.draft.reply {
                HStack(spacing: 4) {
                    ReplyBar(
                        reply: reply, composer: composer, account: account, window: window,
                        open: openOriginal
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

/// When to look up again the message that the field is about: it can be edited, deleted or loaded
/// meanwhile.
struct SubjectLookup: Equatable {
    private let window: ObjectIdentifier?
    private let revision: Int?

    init(_ window: ConversationWindow?) {
        self.window = window.map(ObjectIdentifier.init)
        revision = window?.timeline.image?.revision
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
