//! What can be done with a message, in the groups and the order that its menu has. The menu on a hold
//! and VoiceOver offer the same. What the person may not do is left out. Names, icons and carrying it
//! out are the screen's.

public import Foundation
public import PapoFFI

public enum MessageOffer: Hashable, Sendable {
    /// Sends an unsent message again.
    case retry
    case reply
    case edit
    /// Changes the cards that were written for it.
    case editCards
    /// For everyone in the conversation, as is the way back.
    case pin
    case unpin
    case copyText
    /// Shows all of a link's card.
    case readCard(LinkPreview.ID)
    case openLink(URL)
    case copyLink(URL)
    /// Puts these videos of the message among the person's photos.
    case saveVideos([FfiAttachment])
    /// Hands videos that Photos does not take to another app or a folder.
    case shareVideos([FfiAttachment])
    /// The same for sounds, which are shown without a way to get their file.
    case shareSounds([FfiAttachment])
    /// Copies the text as it was written.
    case copyMarkdown
    /// Copies the server's ID of the message.
    case copyId
    /// Shows who reacted.
    case viewReactions
    /// Deletes an unsent message from this device.
    case discard
    /// Deletes a message for everyone.
    case delete
}

public enum MessageMenuEntry: Hashable, Sendable {
    case offer(MessageOffer)
    /// Opens a menu of its own, with `MessageLink.offers`.
    case link(MessageLink)
}

extension MessageLink {
    public var offers: [MessageOffer] {
        (card.map { [.readCard($0)] } ?? []) + [.openLink(url), .copyLink(url)]
    }
}

extension MessageRow {
    /// The groups of the menu, none of them empty. `allowed` is what the account may do with the
    /// message, by `MessageAllowances`; copying needs no permission. `cutCards` are the cards that
    /// show less than there is to read.
    public func menu(
        allowed: FfiMessageActions?, cutCards: Set<LinkPreview.ID> = []
    ) -> [[MessageMenuEntry]] {
        let groups = isUnsent ? menuOfUnsent : menuOfSent(allowed, cutCards)
        return groups.filter { !$0.isEmpty }
    }

    /// Without the ID, which only this device knows.
    private var menuOfUnsent: [[MessageMenuEntry]] {
        let needsDecision = sendState?.needsDecision == true
        return [
            (resending != nil ? [.offer(.retry)] : []) + copyingText,
            needsDecision ? [.offer(.discard)] : [],
        ]
    }

    private func menuOfSent(
        _ allowed: FfiMessageActions?, _ cutCards: Set<LinkPreview.ID>
    ) -> [[MessageMenuEntry]] {
        let copyingMarkdown: [MessageMenuEntry] = blocks.isEmpty ? [] : [.offer(.copyMarkdown)]
        // A deletion that failed is tried again under the message. Another one would wait for it.
        let canBeDeleted = allowed?.allowsDeleting == true && deletion == nil
        return [
            (allowed?.reply == true ? [.offer(.reply)] : [])
                + (allowed?.edit == true ? editing : []) + pinning(allowed) + copyingText,
            leading(to: cutCards) + takingFiles + copyingMarkdown + [.offer(.copyId)]
                + (allowed?.viewReactions == true ? [.offer(.viewReactions)] : []),
            canBeDeleted ? [.offer(.delete)] : [],
        ]
    }

    private var editing: [MessageMenuEntry] {
        hasWrittenCards ? [.offer(.edit), .offer(.editCards)] : [.offer(.edit)]
    }

    /// The links, and with each of them the card that stands for it. An app's own card may stand for
    /// none.
    private func leading(to cutCards: Set<LinkPreview.ID>) -> [MessageMenuEntry] {
        let cut = previews.filter { cutCards.contains($0.id) }
        let links = links.map { link in
            var link = link
            link.card = cut.first { $0.page == link.url }?.id
            return link
        }
        let alone = cut.filter { preview in !links.contains { $0.card == preview.id } }
        return alone.map { .offer(.readCard($0.id)) } + links.map(MessageMenuEntry.link)
    }

    /// Each video gets one way out of Papo. A picture has its own in the viewer.
    private var takingFiles: [MessageMenuEntry] {
        let videos = attachments.filter { $0.showing == .video }
        let saved = videos.filter(\.fitsInPhotos)
        let shared = videos.filter { !$0.fitsInPhotos }
        let sounds = attachments.filter { $0.showing == .sound }
        return (saved.isEmpty ? [] : [.offer(.saveVideos(saved))])
            + (shared.isEmpty ? [] : [.offer(.shareVideos(shared))])
            + (sounds.isEmpty ? [] : [.offer(.shareSounds(sounds))])
    }

    private func pinning(_ allowed: FfiMessageActions?) -> [MessageMenuEntry] {
        switch allowed?.pin {
        case .pin: [.offer(.pin)]
        case .unpin: [.offer(.unpin)]
        case .unsupported, nil: []
        }
    }

    private var copyingText: [MessageMenuEntry] { blocks.isEmpty ? [] : [.offer(.copyText)] }
}

extension FfiAttachment {
    /// Whether a video is of a kind that Apple's Photos takes, by its name where the server found no
    /// kind for it.
    fileprivate var fitsInPhotos: Bool {
        if let mimeType, mimeType.hasPrefix("video/") {
            return ["mp4", "quicktime", "x-m4v", "3gpp", "3gpp2"]
                .contains(mimeType.dropFirst("video/".count))
        }
        let ending = NSString(string: originalFileName ?? "").pathExtension.lowercased()
        return ["mp4", "mov", "m4v", "3gp", "3g2"].contains(ending)
    }
}

extension FfiMessageActions {
    /// What is left of it in the panel of pinned messages: all else goes on in the conversation or in
    /// a panel of its own.
    public var amongPins: FfiMessageActions {
        FfiMessageActions(
            reply: false, edit: false, react: false, viewReactions: false, pin: pin, delete: nil)
    }

    fileprivate var allowsDeleting: Bool {
        switch delete {
        case .author, .moderator: true
        case .unsupported, nil: false
        }
    }
}
