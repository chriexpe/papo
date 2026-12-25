//! What can be done with a message, in the groups and the order that its menu has. The menu on a
//! hold, the one behind ⋯ and VoiceOver all offer the same. What the person may not do is left out.
//! Names, icons and carrying it out are the screen's.

public import Foundation

public enum MessageOffer: Hashable, Sendable {
    /// Sends an unsent message again.
    case retry
    case copyText
    case openLink(URL)
    case copyLink(URL)
    /// Copies the text as it was written.
    case copyMarkdown
    /// Copies the server's ID of the message.
    case copyId
    /// Deletes an unsent message from this device.
    case discard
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
    /// The groups of the menu, none of them empty.
    public var menu: [[MessageMenuEntry]] {
        let groups = isUnsent ? menuOfUnsent : menuOfSent
        return groups.filter { !$0.isEmpty }
    }

    /// Without the ID, which only this device knows.
    private var menuOfUnsent: [[MessageMenuEntry]] {
        let canBeSentAgain = pending?.resending != nil
        let needsDecision = sendState?.needsDecision == true
        return [
            (canBeSentAgain ? [.offer(.retry)] : []) + copyingText,
            needsDecision ? [.offer(.discard)] : [],
        ]
    }

    private var menuOfSent: [[MessageMenuEntry]] {
        let copyingMarkdown: [MessageMenuEntry] = blocks.isEmpty ? [] : [.offer(.copyMarkdown)]
        return [
            copyingText,
            links.map(MessageMenuEntry.link) + copyingMarkdown + [.offer(.copyId)],
        ]
    }

    private var copyingText: [MessageMenuEntry] { blocks.isEmpty ? [] : [.offer(.copyText)] }
}
