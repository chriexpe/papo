//! The pinned messages of the conversation on the screen: pinning one or taking its pin away, and
//! saying what became of that, and opening the panel that shows them all.

import PapoModel
import SwiftUI

@Observable
final class ConversationPins {
    let messages: PinnedMessages
    fileprivate var panelIsShown = false

    init(of account: OpenAccount, channelId: String) {
        messages = PinnedMessages(of: account, channelId: channelId)
    }

    func showPanel() {
        panelIsShown = true
    }

    /// Says nothing when it is so already, as when somebody else was quicker than the open menu.
    func setPinned(_ isPinned: Bool, _ message: MessageRow, telling outcomes: Outcomes) {
        Task {
            do {
                let isDone = try await messages.setPinned(isPinned, message.id)
                // The message looks as before. In the panel its card goes, which says enough.
                guard isDone, !panelIsShown else { return }
                outcomes.confirm(
                    isPinned ? String(localized: "Pinned") : String(localized: "Unpinned"))
            } catch {
                outcomes.report(
                    isPinned
                        ? String(localized: "Couldn’t pin the message.")
                        : String(localized: "Couldn’t unpin the message."))
            }
        }
    }
}

extension View {
    /// Keeps `pins` current, and shows their panel when it is asked for, until the conversation is
    /// gone. `open` goes to a message that was chosen there.
    func pinnedMessages(
        _ pins: ConversationPins, in subject: ConversationSubject?, isGone: Bool,
        of account: OpenAccount, actions: MessageActions,
        open: @escaping (_ message: MessageRow) -> Void
    ) -> some View {
        modifier(
            PinnedMessagesPanel(
                pins: pins, subject: subject, isGone: isGone, account: account, actions: actions,
                open: open))
    }
}

private struct PinnedMessagesPanel: ViewModifier {
    let pins: ConversationPins
    let subject: ConversationSubject?
    let isGone: Bool
    let account: OpenAccount
    let actions: MessageActions
    let open: (_ message: MessageRow) -> Void

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var pins = pins
        content
            // One that is gone would only be asked for again and again. It can come back.
            .pageTask(id: isGone) {
                guard !isGone else { return }
                await model.keepFollowing { try await pins.messages.follow() }
            }
            .sheet(isPresented: $pins.panelIsShown) {
                PinsPanel(
                    pins: pins.messages, place: subject?.place ?? "", account: account,
                    actions: actions
                ) { message in
                    pins.panelIsShown = false
                    open(message)
                }
            }
            .onChange(of: isGone) {
                if isGone { pins.panelIsShown = false }
            }
    }
}

extension ConversationSubject {
    /// As it is called away from its own page.
    fileprivate var place: String {
        if case .channel(let channel) = self, channel.kind == .text { "#\(name)" } else { name }
    }
}
