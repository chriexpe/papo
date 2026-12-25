//! One thing that a person changes about themselves on a server.

public import PapoFFI

/// What a person says of whether they are there. Offline is nothing to choose.
public enum OwnPresence: CaseIterable, Sendable {
    case available, away, busy

    /// Nil for a mark that tells nothing of the choice, as while there is no connection.
    init?(_ mark: FfiPresenceMark?) {
        switch mark {
        case .available: self = .available
        case .away: self = .away
        case .busy: self = .busy
        case .offline, .unknown, nil: return nil
        }
    }

    /// The backend keeps what is not the usual, and nothing for someone who is available.
    var status: String? {
        switch self {
        case .available: nil
        case .away: "away"
        case .busy: "busy"
        }
    }
}

public enum ProfileChange: Sendable {
    case presence(OwnPresence)
    /// To these words, or to none with an empty text.
    case text(ProfileText, String)
    case photo(ChosenPicture, PictureCrop)
    case banner(ChosenPicture, PictureCrop)
    case noBanner

    /// What it changes. Two changes of one part would race each other.
    public enum Part: Hashable, Sendable {
        case presence, photo, banner
        case text(ProfileText)
    }

    public var part: Part {
        switch self {
        case .presence: .presence
        case .text(let text, _): .text(text)
        case .photo: .photo
        case .banner, .noBanner: .banner
        }
    }

    /// Whether it is so by now, as far as that can be told. The server may have taken what it did not
    /// answer.
    @MainActor
    public func isSettled(_ own: OwnProfile, _ profile: FfiProfileItem?) -> Bool {
        switch self {
        case .presence(let presence): own.presence == presence
        case .text(let text, let words): profile != nil && (text.words(in: profile) ?? "") == words
        case .noBanner: profile != nil && profile?.bannerMedia == nil
        case .photo, .banner: false
        }
    }
}
