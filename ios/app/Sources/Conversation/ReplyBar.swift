//! Over the field while a message is being answered: which one, whether its author is notified, and
//! the way out. A tap on it goes to that message.

import PapoFFI
import PapoModel
import SwiftUI

struct ReplyBar: View {
    let composer: Composer
    let account: OpenAccount
    /// Knows the message that is answered. Nil while the conversation opens.
    let window: ConversationWindow?
    let open: (_ messageId: String) -> Void

    var body: some View {
        if let reply = composer.draft.reply {
            HStack(spacing: 4) {
                ReplyLine(
                    reply: reply, account: account, window: window,
                    notify: { notifies in
                        composer.reply(
                            to: .init(messageId: reply.messageId, notifiesAuthor: notifies))
                    },
                    open: { open(reply.messageId) }
                )
                // Another message starts with nothing known of it.
                .id(reply.messageId)
                IconButton("x", "Cancel reply") { composer.reply(to: nil) }
                    .foregroundStyle(Color.papoMuted)
                    .accessibilityIdentifier("cancel-reply")
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
        }
    }
}

private struct ReplyLine: View {
    let reply: MessageDraft.Reply
    let account: OpenAccount
    let window: ConversationWindow?
    let notify: (_ notifies: Bool) -> Void
    let open: () -> Void

    /// Nil until it was looked up.
    @State private var original: MessageRow.Reply.Original?
    @ScaledMetric(relativeTo: .subheadline) private var iconSide: CGFloat = 16

    /// When to look the message up again: it can be edited, deleted or loaded meanwhile.
    private struct Lookup: Equatable {
        let window: ObjectIdentifier?
        let revision: Int?
    }

    var body: some View {
        HStack(spacing: 8) {
            if case .deleted = original {
                line
            } else {
                Button(action: open) { line.contentShape(.rect) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the original message")
                    .accessibilityIdentifier("reply-bar")
            }
            if let notifies = reply.notifiesAuthor, let author, !isOwn {
                MentionSwitch(name: author.shownName, isOn: notifies) { notify(!notifies) }
            }
        }
        .task(
            id: Lookup(
                window: window.map(ObjectIdentifier.init),
                revision: window?.timeline.image?.revision)
        ) {
            guard let found = await window?.original(reply.messageId), !Task.isCancelled else {
                return
            }
            original = found
        }
    }

    private var line: some View {
        HStack(spacing: 8) {
            Image(decorative: "reply").resizable().frame(width: iconSide, height: iconSide)
                .foregroundStyle(Color.papoLink)
            Text(verbatim: words)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.papoMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var words: String {
        guard let original else { return "" }
        let said = original.words(among: account.people)
        guard let author else { return said }
        return isOwn
            ? String(localized: "Replying to yourself: \(said)")
            : String(localized: "Reply to \(author.shownName): \(said)")
    }

    private var author: MessageAuthor? {
        guard case .known(let author, let avatar, _) = original else { return nil }
        return account.people.author(author, avatar: avatar)
    }

    private var isOwn: Bool {
        guard case .known(let author, _, _) = original else { return false }
        return author == .person(userId: account.id.userId)
    }
}

/// Whether the reply notifies the person it answers.
private struct MentionSwitch: View {
    let name: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Text(verbatim: "@")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isOn ? Color.papoLink : .papoMuted)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(isOn ? Color.papoSelected : .clear, in: .capsule)
                .overlay {
                    if !isOn { Capsule().strokeBorder(Color.papoMuted.opacity(0.4)) }
                }
                .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mention \(name)")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("reply-mention")
    }
}
