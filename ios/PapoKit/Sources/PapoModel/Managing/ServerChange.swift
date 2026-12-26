//! One thing that somebody changes about a server as a whole.

public import PapoFFI

public enum ServerChange: Sendable {
    case name(String)
    case picture(ChosenPicture, PictureCrop)
    /// Everybody who has the address may join. Whoever is signed in is signed out by it.
    case open
    /// Only who knows this password may join. Everybody is signed out, and needs it to sign in again.
    case closed(password: String)

    /// What it changes. Two changes of one part would race each other.
    public enum Part: Hashable, Sendable {
        case name, picture, access
    }

    public var part: Part {
        switch self {
        case .name: .name
        case .picture: .picture
        case .open, .closed: .access
        }
    }
}
