//! A GIF as the account's library has it, and one in a message that could be in it. What makes a
//! message's picture a GIF that can be kept, and what a copy is, are the SDK's to say.

public import PapoFFI

/// One to pick and to send.
public enum LibraryGif: Identifiable, Hashable, Sendable {
    /// Is sent as its link.
    case giphy(FfiGif)
    /// The account's own copy of any other GIF, which is sent as a file.
    case own(FfiOwnedGif)

    public enum ID: Hashable, Sendable {
        case giphy(String)
        case own(String)
    }

    public var id: ID {
        switch self {
        case .giphy(let gif): .giphy(gif.id)
        case .own(let gif): .own(gif.id)
        }
    }

    /// What GIPHY calls it, or the name of the file.
    public var title: String {
        switch self {
        case .giphy(let gif): gif.title
        case .own(let gif): gif.title
        }
    }

    /// What to load to draw it in a tile, moving. GIPHY has a smaller one for that.
    public var tileSource: FfiMediaSource {
        switch self {
        case .giphy(let gif): .external(url: gif.previewUrl.isEmpty ? gif.url : gif.previewUrl)
        case .own(let gif): .ownedGif(id: gif.id)
        }
    }

    /// Only its shape: the tile's file can be smaller. Unknown where GIPHY did not say.
    public var size: FfiMediaSize {
        let sizes: [(width: UInt32, height: UInt32)] =
            switch self {
            case .giphy(let gif):
                [(gif.previewWidth, gif.previewHeight), (gif.width, gif.height)]
            case .own(let gif): [(gif.width, gif.height)]
            }
        return sizes.first { $0.width > 0 && $0.height > 0 }
            .map { .shape(widthPx: $0.width, heightPx: $0.height) } ?? .unknown
    }

    /// Nil for what is no GIF.
    init?(_ item: FfiExpressionItem) {
        if let gif = item.gif {
            self = .giphy(gif)
        } else if let gif = item.ownedGif {
            self = .own(gif)
        } else {
            return nil
        }
    }
}

/// One that can be a favorite.
public enum KeepableGif: Hashable, Sendable {
    /// Is one by its ID.
    case library(LibraryGif)
    /// Any GIF of a message that is not GIPHY's. The account keeps a copy of it.
    case file(FfiOwnedGifSource, title: String)

    /// The same for the same GIF, whatever else is known of it.
    enum Key: Hashable {
        case library(LibraryGif.ID)
        case file(FfiOwnedGifSource)
    }

    var key: Key {
        switch self {
        case .library(let gif): .library(gif.id)
        case .file(let source, _): .file(source)
        }
    }
}

extension FfiMessage {
    /// The GIF that one of the message's pictures is, if it can be a favorite. Loads nothing.
    public func keepableGif(in picture: MessageMedia) -> KeepableGif? {
        guard picture.kind == .gif else { return nil }
        let source: FfiOwnedGifSource
        switch picture.original {
        case .attachment(let id):
            source = .attachment(id: id)
        case .embedImage(let embed, let revision):
            if let gif = try? favoriteGifForEmbed(embedId: embed) { return .library(.giphy(gif)) }
            source = .embedImage(embed: embed, revision: revision)
        default:
            return nil
        }
        return ownedGifCandidates().first { $0.source == source }
            .map { .file($0.source, title: $0.title) }
    }
}
