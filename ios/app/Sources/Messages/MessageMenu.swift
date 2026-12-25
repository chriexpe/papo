//! What can be done with a message: what opens when it is held, behind the ⋯ beside its author's name
//! and the line that says it was not sent, and for VoiceOver. PapoKit says which entries there are;
//! this names them and carries them out.

import PapoModel
import SwiftUI

struct MessageMenu {
    let row: MessageRow
    let names: MentionNames
    let account: OpenAccount
    let actions: MessageActions
    /// The first row, `ReactionPalette`, is not among them.
    let groups: [[MessageMenuEntry]]
    let mayReact: Bool

    /// `isAmongPins` is for the panel of pinned messages, where less can be done with one.
    /// `mayOnlyBeCopied` is for one that may be in another conversation, whose rights are unknown.
    init(
        row: MessageRow, names: MentionNames, account: OpenAccount, actions: MessageActions,
        isAmongPins: Bool = false, mayOnlyBeCopied: Bool = false
    ) {
        self.row = row
        self.names = names
        self.account = account
        self.actions = actions
        let rights = mayOnlyBeCopied ? nil : actions.allowed(row)
        let allowed = isAmongPins ? rights?.amongPins : rights
        // Read only for a row with cards, because whoever reads it is drawn again with each new one.
        let mayBeCut = !isAmongPins && !row.previews.isEmpty
        groups = row.menu(allowed: allowed, cutCards: mayBeCut ? actions.cards.cutCards : [])
        mayReact = allowed?.react == true
    }

    func take(_ offer: MessageOffer) {
        switch offer {
        case .retry:
            if let unsent = row.pending { actions.sendAgain(unsent) }
        case .reply:
            actions.reply(row)
        case .edit:
            actions.edit(row)
        case .pin:
            actions.setPinned(true, row)
        case .unpin:
            actions.setPinned(false, row)
        case .copyText:
            copy(MessageText.copied(row.blocks, names))
        case .readCard(let id):
            if let card = row.previews.first(where: { $0.id == id }) { actions.cards.open(card) }
        case .openLink(let url):
            actions.openLink(url)
        case .copyLink(let url):
            copy(url.absoluteString)
        case .saveVideos(let videos):
            actions.saveVideos(videos)
        case .shareVideos(let files), .shareSounds(let files):
            actions.share(files)
        case .copyMarkdown:
            copy(row.markdown(in: account.session))
        case .copyId:
            copy(row.id)
        case .viewReactions:
            actions.reactions.view(row, nil)
        case .discard:
            if let unsent = row.pending { actions.discard(unsent) }
        case .delete:
            actions.delete(row)
        }
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
    }
}

extension MessageOffer {
    fileprivate var name: String {
        switch self {
        case .retry: String(localized: "Retry")
        case .reply: String(localized: "Reply")
        case .edit: String(localized: "Edit")
        case .pin: String(localized: "Pin")
        case .unpin: String(localized: "Unpin")
        case .copyText: String(localized: "Copy text")
        case .readCard: String(localized: "Preview")
        case .openLink: String(localized: "Open link")
        case .copyLink: String(localized: "Copy link")
        case .saveVideos(let videos):
            videos.count == 1 ? String(localized: "Save video") : String(localized: "Save videos")
        case .shareVideos(let videos):
            videos.count == 1
                ? String(localized: "Share video") : String(localized: "Share videos")
        case .shareSounds(let sounds):
            sounds.count == 1
                ? String(localized: "Share audio file") : String(localized: "Share audio files")
        case .copyMarkdown: String(localized: "Copy as Markdown")
        case .copyId: String(localized: "Copy ID")
        case .viewReactions: String(localized: "View reactions")
        case .discard: String(localized: "Discard")
        case .delete: String(localized: "Delete message")
        }
    }

    /// Apple's own where Papo has none.
    fileprivate var image: UIImage? { UIImage(named: icon) ?? UIImage(systemName: icon) }

    private var icon: String {
        switch self {
        case .retry: "rotate"
        case .reply: "reply"
        case .edit: "edit"
        case .pin, .unpin: "pin"
        case .copyText, .copyLink: "copy"
        case .readCard: "doc.text.magnifyingglass"
        case .openLink: "external"
        case .saveVideos: "download"
        case .shareVideos, .shareSounds: "square.and.arrow.up"
        case .copyMarkdown: "markdown"
        case .copyId: "id"
        case .viewReactions: "smile"
        case .discard, .delete: "trash"
        }
    }

    fileprivate var isDestructive: Bool { self == .discard || self == .delete }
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
        .menuOrder(.fixed)
        .accessibilityLabel("Message actions")
        .accessibilityIdentifier("message-actions")
    }
}

/// For SwiftUI's menus.
struct MessageMenuItems: View {
    let menu: MessageMenu

    var body: some View {
        ReactionPalette(menu: menu)
        ForEach(menu.groups, id: \.self) { group in
            Section {
                ForEach(group, id: \.self) { entry in item(entry) }
            }
        }
    }

    @ViewBuilder private func item(_ entry: MessageMenuEntry) -> some View {
        switch entry {
        case .offer(let offer):
            button(offer)
        case .link(let link):
            Menu {
                ForEach(link.offers, id: \.self) { offer in button(offer) }
            } label: {
                Label(link.name, image: "link")
            }
        }
    }

    private func button(_ offer: MessageOffer) -> some View {
        Button(role: offer.isDestructive ? .destructive : nil) {
            menu.take(offer)
        } label: {
            Label {
                Text(verbatim: offer.name)
            } icon: {
                offer.image.map(Image.init(uiImage:))
            }
        }
    }
}

/// For VoiceOver, whose list of actions has no menus in it: an action of a link says which one.
struct MessageSpokenActions: View {
    let menu: MessageMenu

    var body: some View {
        ForEach(menu.groups.flatMap(\.self), id: \.self) { entry in
            switch entry {
            case .offer(let offer):
                button(offer, name: offer.name)
            case .link(let link):
                ForEach(link.offers, id: \.self) { offer in
                    button(offer, name: "\(offer.name), \(link.name)")
                }
            }
        }
        // Last, which is the first on the way back: the others would be six steps further off.
        ReactionSpokenActions(menu: menu)
    }

    private func button(_ offer: MessageOffer, name: String) -> some View {
        Button {
            menu.take(offer)
        } label: {
            Text(verbatim: name)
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
        let menu = MessageMenu(row: message, names: names, account: account, actions: actions)
        guard !menu.groups.isEmpty else { return nil }
        var parts = menu.groups.map { group in
            UIMenu(options: .displayInline, children: group.map(menu.element))
        }
        if let palette = menu.palette { parts.insert(palette, at: 0) }
        return UIMenu(children: parts)
    }
}

extension MessageMenu {
    fileprivate func element(_ entry: MessageMenuEntry) -> UIMenuElement {
        switch entry {
        case .offer(let offer):
            action(offer)
        case .link(let link):
            UIMenu(
                title: link.name, image: UIImage(named: "link"), children: link.offers.map(action))
        }
    }

    private func action(_ offer: MessageOffer) -> UIAction {
        UIAction(
            title: offer.name, image: offer.image,
            attributes: offer.isDestructive ? .destructive : []
        ) { _ in take(offer) }
    }
}
