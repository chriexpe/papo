//! How far a message goes along with a finger that swipes it to the left, and whether letting go
//! answers it. All lengths are points.

public import Foundation

public struct ReplySwipe: Equatable, Sendable {
    /// From here on, letting go answers the message.
    public static let reach: CGFloat = 64
    /// The message goes no further.
    public static let limit: CGFloat = 88

    /// How far the message is to the left of its place.
    public private(set) var distance: CGFloat = 0

    public init() {}

    /// Whether a finger that moves like this swipes a message. To the right goes back, and up and down
    /// scrolls.
    public static func begins(rightward: CGFloat, downward: CGFloat) -> Bool {
        rightward < 0 && abs(rightward) > abs(downward)
    }

    public var answers: Bool { distance >= Self.reach }

    /// How much of the way to an answer is done, from 0 to 1.
    public var share: Double { min(distance / Self.reach, 1) }

    /// Follows a finger that is `rightward` of where it began. Returns whether letting go answers the
    /// message now and did not before.
    public mutating func follow(rightward: CGFloat) -> Bool {
        let answered = answers
        distance = min(max(-rightward, 0), Self.limit)
        return answers && !answered
    }
}
