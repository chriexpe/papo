//! Which message is being answered, and whether its author is notified. A tap on it goes to that
//! message. It also says so when that one is gone, which ends the reply.

import PapoFFI
import PapoModel
import SwiftUI

struct ReplyBar: View {
    let reply: MessageDraft.Reply
    let composer: Composer
    let account: OpenAccount
    let window: ConversationWindow?
    let open: (_ messageId: String) -> Void

    @Environment(AppModel.self) private var model
    /// Nil until it was looked up.
    @State private var original: MessageRow.Reply.Original?

    /// When to look the message up again: it can be edited, deleted or loaded meanwhile.
    private struct Lookup: Equatable {
        let window: ObjectIdentifier?
        let revision: Int?
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                open(reply.messageId)
            } label: {
                SubjectLine(icon: "reply", words: words)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the original message")
            .accessibilityIdentifier("reply-bar")
            if let notifies = reply.notifiesAuthor, let author, !isOwn {
                MentionSwitch(name: author.shownName, isOn: notifies) {
                    composer.reply(
                        to: .init(messageId: reply.messageId, notifiesAuthor: !notifies))
                }
            }
        }
        .task(
            id: Lookup(
                window: window.map(ObjectIdentifier.init),
                revision: window?.timeline.image?.revision)
        ) {
            guard let window, let found = await composer.original(in: window) else { return }
            original = found
            if case .deleted = found {
                model.outcomes.report(String(localized: "Original message deleted"))
            }
        }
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
