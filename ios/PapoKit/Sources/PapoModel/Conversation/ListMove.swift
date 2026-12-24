//! Where the list of messages goes when the reader did not take it there. `ConversationVisit` sends
//! it, and the list on screen decides how it gets there.

public enum ListPlace: Equatable, Sendable {
    /// The end of the newest message. A list that is there stays there as messages arrive.
    case newest
    /// This message at the top.
    case message(String)
}

public struct ListMove: Equatable, Sendable {
    public let place: ListPlace

    /// Tells two requests for the same place apart.
    public let number: Int
}
