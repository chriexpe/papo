//! What can be done with a message: what opens when it is held, behind the ⋯ beside its author's name
//! and the line that says it was not sent, and for VoiceOver.

import PapoFFI
import PapoModel
import SwiftUI

struct MessageMenu {
    let row: MessageRow
    let names: MentionNames
    let actions: MessageActions

    enum Choice {
        case retry, copyText, discard

        var name: String {
            switch self {
            case .retry: String(localized: "Retry")
            case .copyText: String(localized: "Copy text")
            case .discard: String(localized: "Discard")
            }
        }

        var icon: String {
            switch self {
            case .retry: "rotate"
            case .copyText: "copy"
            case .discard: "trash"
            }
        }
    }

    /// The message itself, once it did not go. `pending` may also be an edit or a deletion.
    private var unsent: FfiOperation? {
        row.sendState?.needsDecision == true ? row.pending : nil
    }

    /// What leaves the message as it is.
    var choices: [Choice] {
        var choices: [Choice] = []
        if unsent?.resending != nil { choices.append(.retry) }
        if !row.blocks.isEmpty { choices.append(.copyText) }
        return choices
    }

    /// What destroys it, apart from the others.
    var removal: Choice? { unsent == nil ? nil : .discard }

    var isEmpty: Bool { choices.isEmpty && removal == nil }

    func take(_ choice: Choice) {
        switch choice {
        case .retry:
            if let unsent { actions.sendAgain(unsent) }
        case .copyText:
            UIPasteboard.general.string = MessageText.copied(row.blocks, names)
        case .discard:
            if let unsent { actions.discard(unsent) }
        }
    }
}

/// The ⋯ in the heading of a group. A message that goes on in the group is held instead.
struct MessageMenuButton: View {
    let menu: MessageMenu

    var body: some View {
        Menu {
            MessageMenuItems(menu: menu).tint(.primary)
        } label: {
            Image("more")
                .foregroundStyle(Color.papoMuted)
                .contentShape(.rect.inset(by: -12))
        }
        .accessibilityLabel("Message actions")
        .accessibilityIdentifier("message-actions")
    }
}

/// For SwiftUI's menus.
struct MessageMenuItems: View {
    let menu: MessageMenu

    var body: some View {
        ForEach(menu.choices, id: \.self) { choice in
            Button {
                menu.take(choice)
            } label: {
                Label(choice.name, image: choice.icon)
            }
        }
        if let removal = menu.removal {
            Section {
                Button(role: .destructive) {
                    menu.take(removal)
                } label: {
                    Label(removal.name, image: removal.icon)
                }
            }
        }
    }
}

extension UIMenu {
    /// Nil for a row that nothing can be done with.
    static func message(
        _ row: TimelineRow, of account: OpenAccount, actions: MessageActions
    ) -> UIMenu? {
        guard let message = row.message else { return nil }
        let names = account.people.names(
            of: message.text.mentioned, nobody: String(localized: "@unknown"))
        let menu = MessageMenu(row: message, names: names, actions: actions)
        guard !menu.isEmpty else { return nil }
        let choices = menu.choices.map { menu.action($0, attributes: []) }
        let removal = menu.removal.map { menu.action($0, attributes: .destructive) }
        let apart = removal.map { UIMenu(options: .displayInline, children: [$0]) }
        return UIMenu(children: choices + (apart.map { [$0] } ?? []))
    }
}

extension MessageMenu {
    fileprivate func action(
        _ choice: Choice, attributes: UIMenuElement.Attributes
    ) -> UIAction {
        UIAction(
            title: choice.name, image: UIImage(named: choice.icon), attributes: attributes
        ) { _ in take(choice) }
    }
}
