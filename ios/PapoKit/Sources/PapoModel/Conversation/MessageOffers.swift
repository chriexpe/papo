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
    case copyText
    case openLink(URL)
    case copyLink(URL)
    /// Puts these videos of the message among the person's photos.
    case saveVideos([FfiAttachment])
    /// Copies the text as it was written.
    case copyMarkdown
    /// Copies the server's ID of the message.
    case copyId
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
        let videos = attachments.filter(\.fitsInPhotos)
        let savingVideos: [MessageMenuEntry] = videos.isEmpty ? [] : [.offer(.saveVideos(videos))]
        // A deletion that failed is tried again under the message. Another one would wait for it.
        let canBeDeleted = allowed?.allowsDeleting == true && deletion == nil
        return [
            (allowed?.reply == true ? [.offer(.reply)] : [])
                + (allowed?.edit == true ? [.offer(.edit)] : []) + copyingText,
            links.map(MessageMenuEntry.link) + savingVideos + copyingMarkdown + [.offer(.copyId)],
            canBeDeleted ? [.offer(.delete)] : [],
        ]
    }

    private var copyingText: [MessageMenuEntry] { blocks.isEmpty ? [] : [.offer(.copyText)] }
}

extension FfiAttachment {
    /// Whether it is a video of a kind that Apple's Photos takes. A picture is saved from its viewer.
    fileprivate var fitsInPhotos: Bool {
        showing == .video && ["video/mp4", "video/quicktime", "video/x-m4v"].contains(mimeType)
    }
}

extension FfiMessageActions {
    fileprivate var allowsDeleting: Bool {
        switch delete {
        case .author, .moderator: true
        case .unsupported, nil: false
        }
    }
}
