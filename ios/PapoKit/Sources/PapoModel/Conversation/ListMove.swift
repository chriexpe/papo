//! Where the list of messages goes when the reader did not take it there. `ConversationVisit` sends
//! it, and the list on screen decides how it gets there.

public import PapoFFI

public enum ListPlace: Equatable, Sendable {
    /// The end of the newest message. A list that is there stays there as messages arrive.
    case newest
    /// This message at the top.
    case message(String)
    /// Where the reader left it.
    case left(FfiReadingPosition)

    /// Nil for the newest one, whichever that is.
    public var messageId: String? {
        switch self {
        case .newest: nil
        case .message(let messageId): messageId
        case .left(let position): position.messageId
        }
    }
}

public struct ListMove: Equatable, Sendable {
    public let place: ListPlace

    /// Tells two requests for the same place apart.
    public let number: Int
}
