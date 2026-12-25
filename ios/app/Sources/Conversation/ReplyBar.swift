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
    @State private var found: MessageRow.Reply.Original?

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
        .task(id: SubjectLookup(window)) {
            guard let window, let original = await composer.original(in: window)
            else { return }
            found = original
            if case .deleted = original {
                model.outcomes.report(String(localized: "Original message deleted"))
            }
        }
    }

    /// Whoever just chose to answer a message has it on the screen, so it is named without a wait.
    private var original: MessageRow.Reply.Original? {
        found ?? window?.loadedOriginal(reply.messageId)
    }

    private var words: String {
        original?.wordsWhenAnswered(by: account) ?? ""
    }

    private var author: MessageAuthor? { original?.author(among: account.people) }

    private var isOwn: Bool { original?.isOwn(of: account) ?? false }
}

extension MessageRow.Reply.Original {
    /// What stands over the field, or is said, while `account` answers it.
    func wordsWhenAnswered(by account: OpenAccount) -> String {
        let said = words(among: account.people)
        guard let author = author(among: account.people) else { return said }
        return isOwn(of: account)
            ? String(localized: "Replying to yourself: \(said)")
            : String(localized: "Reply to \(author.shownName): \(said)")
    }

    fileprivate func author(among people: People) -> MessageAuthor? {
        guard case .known(let author, let avatar, _) = self else { return nil }
        return people.author(author, avatar: avatar)
    }

    fileprivate func isOwn(of account: OpenAccount) -> Bool {
        guard case .known(let author, _, _) = self else { return false }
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
