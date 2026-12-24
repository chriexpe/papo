//! What stands in for a picture that a person or server does not have.

/// The initials of a name and which of the tile colours it gets. The Android app picks the same
/// ones, so that a person looks the same on both.
public struct NameTile: Equatable, Sendable {
    /// The first letters of the first two words, in capitals.
    public let initials: String
    /// Below `colourCount`.
    public let colour: Int

    public static let colourCount = 6

    public init(_ name: String) {
        initials = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init)
            .joined().uppercased()
        // Java's hash of a string: Swift's own changes every time the app starts.
        let hash = name.utf16.reduce(Int32(0)) { hash, unit in
            hash &* 31 &+ Int32(unit)
        }
        colour = Int(hash & .max) % Self.colourCount
    }
}
