//! What a card shows beside its words: the page's pictures, a clip, or the picture of a video or track
//! that plays in its provider's own player.

public import PapoFFI

public enum LinkCardMedia: Sendable {
    /// The first of the card's `pictures`.
    case picture
    /// All of them, side by side.
    case album
    case clip(Clip)
    case video(Poster)
    case track(Track)

    /// A video that the server passes on.
    public struct Clip: Sendable {
        public let source: FfiMediaSource
        public let size: FfiMediaSize
        public let mimeType: String
        /// What shows until it plays.
        public let picture: FfiCardPicture?
    }

    public struct Poster: Sendable {
        public let picture: FfiCardPicture?
        /// The player's, whose picture often has another shape.
        public let size: FfiMediaSize
        public let lengthSeconds: Int?
        /// Nil for a video that plays only on its page.
        public let player: FfiProviderPlayer?
    }

    public struct Track: Sendable {
        public let cover: FfiCardPicture?
        public let title: String?
        public let artist: String?
        public let lengthSeconds: Int?
        /// Nil for a track that plays only on its page.
        public let player: FfiProviderPlayer?
    }
}

extension FfiLinkCardView {
    /// Only posts have a gallery.
    var allPictures: [FfiCardPicture] {
        pictures.isEmpty ? [picture].compactMap(\.self) : pictures
    }
}

extension LinkCardMedia {
    var showsPictures: Bool {
        switch self {
        case .picture, .album: true
        case .clip, .video, .track: false
        }
    }

    /// Nil for a page without any.
    init?(_ view: FfiLinkCardView) {
        let lengthSeconds = view.details.durationSeconds.map(Int.init)
        switch view.video {
        case .clip(let source, let size, let mime):
            self = .clip(
                Clip(source: source, size: size, mimeType: mime, picture: view.picture))
            return
        case .provider(let player):
            self = .video(
                Poster(
                    picture: view.picture, size: .shape(of: player?.snapshot().aspect),
                    lengthSeconds: lengthSeconds, player: player))
            return
        case nil: break
        }
        switch view.kind {
        case .track:
            self = .track(
                Track(
                    cover: view.picture, title: view.title, artist: view.author,
                    lengthSeconds: lengthSeconds, player: view.track))
        case .video where view.picture != nil:
            self = .video(
                Poster(
                    picture: view.picture, size: .shape(of: nil), lengthSeconds: lengthSeconds,
                    player: nil))
        case .post where view.pictures.count > 1:
            self = .album
        case .post, .communityPost, .video, .article, .generic:
            if view.allPictures.isEmpty { return nil }
            self = .picture
        }
    }
}

extension FfiMediaSize {
    /// Of a player `aspect` times as wide as high. Most are 16 to 9.
    fileprivate static func shape(of aspect: Float?) -> FfiMediaSize {
        guard let aspect, aspect.isFinite, aspect > 0 else {
            return .shape(widthPx: 16, heightPx: 9)
        }
        // The server says how wide it is, and no picture is wider or narrower than this.
        return .shape(widthPx: UInt32((min(max(aspect, 0.1), 10) * 900).rounded()), heightPx: 900)
    }
}
