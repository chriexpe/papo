//! Who wrote a message, as its row shows them just now: a person of the server under their present
//! name, or an app and whoever it speaks for.

public import PapoFFI

public struct MessageAuthor: Equatable, Sendable {
    /// Nil when nobody says who it was.
    public let name: String?
    /// The colour of their role as the server has it, which may be hard to read.
    public let colour: FfiRgb?
    public let picture: FfiMediaSource?
    /// Whether an app posted it, also in another person's name.
    public let isApp: Bool
}

extension People {
    public func author(of message: MessageRow) -> MessageAuthor {
        author(message.author, avatar: message.avatar)
    }

    public func author(_ identity: FfiAuthorIdentity, avatar: FfiAvatarOwner?) -> MessageAuthor {
        let picture = avatar.flatMap(\.picture)
        return switch identity {
        case .person(let id):
            MessageAuthor(
                name: name(of: id), colour: self[id]?.nameColour, picture: picture, isApp: false)
        case .external(let outside):
            MessageAuthor(name: outside.name, colour: nil, picture: picture, isApp: true)
        case .app:
            MessageAuthor(name: nil, colour: nil, picture: picture, isApp: true)
        case .unavailable:
            MessageAuthor(name: nil, colour: nil, picture: picture, isApp: false)
        }
    }
}

extension FfiAvatarOwner {
    /// Nil for an owner this version does not know.
    fileprivate var picture: FfiMediaSource? {
        switch self {
        case .user(let id): .userAvatar(user: id)
        case .webhook(let id): .webhookAvatar(webhook: id)
        case .unavailable: nil
        }
    }
}
