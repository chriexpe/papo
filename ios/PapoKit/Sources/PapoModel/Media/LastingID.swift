//! By which ID something that outlives a row, such as the video that plays in it, knows its message.

extension MessageRow {
    /// The server's ID from the moment that the server has the message. For a while after that the
    /// row of an own one still goes by its local ID, and then another row takes its place.
    public var lastingId: String { isUnsent ? pending?.messageId ?? id : id }
}
