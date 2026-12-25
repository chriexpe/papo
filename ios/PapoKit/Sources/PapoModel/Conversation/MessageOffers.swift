//! What can be done with a message, in the groups and the order that its menu has. The menu on a
//! hold, the one behind ⋯ and VoiceOver all offer the same. What the person may not do is left out.
//! Names, icons and carrying it out are the screen's.

public import Foundation
public import PapoFFI

public enum MessageOffer: Hashable, Sendable {
    /// Sends an unsent message again.
    case retry
    case reply
    case edit
    /// For everyone in the conversation, as is the way back.
    case pin
    case unpin
    case copyText
    case openLink(URL)
    case copyLink(URL)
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
    public var offers: [MessageOffer] { [.openLink(url), .copyLink(url)] }
}

extension MessageRow {
    /// The groups of the menu, none of them empty. `allowed` is what the account may do with the
    /// message, by `MessageAllowances`; copying needs no permission.
    public func menu(allowed: FfiMessageActions?) -> [[MessageMenuEntry]] {
        let groups = isUnsent ? menuOfUnsent : menuOfSent(allowed)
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

    private func menuOfSent(_ allowed: FfiMessageActions?) -> [[MessageMenuEntry]] {
        let copyingMarkdown: [MessageMenuEntry] = blocks.isEmpty ? [] : [.offer(.copyMarkdown)]
        // A deletion that failed is tried again under the message. Another one would wait for it.
        let canBeDeleted = allowed?.allowsDeleting == true && deletion == nil
        return [
            (allowed?.reply == true ? [.offer(.reply)] : [])
                + (allowed?.edit == true ? [.offer(.edit)] : []) + pinning(allowed) + copyingText,
            links.map(MessageMenuEntry.link) + copyingMarkdown + [.offer(.copyId)]
                + (allowed?.viewReactions == true ? [.offer(.viewReactions)] : []),
            canBeDeleted ? [.offer(.delete)] : [],
        ]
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
