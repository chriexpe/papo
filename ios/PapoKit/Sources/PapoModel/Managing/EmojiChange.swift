//! One thing that somebody changes about a server's own emoji. A name stays as it was given: no server
//! takes another one for an emoji.

public enum EmojiChange: Sendable {
    /// Without a crop the file goes up as it is, which `ChosenPicture.staysWholeAsEmoji` allows.
    case add(ChosenPicture, PictureCrop?, name: String)
    case delete(id: String, name: String)

    /// What it changes. Two changes of one part would race each other.
    public enum Part: Hashable, Sendable {
        /// One at a time: the page has one place that says how it goes.
        case adding
        case emoji(id: String)
    }

    public var part: Part {
        switch self {
        case .add: .adding
        case .delete(let id, _): .emoji(id: id)
        }
    }

    public var name: String {
        switch self {
        case .add(_, _, let name), .delete(_, let name): name
        }
    }
}
