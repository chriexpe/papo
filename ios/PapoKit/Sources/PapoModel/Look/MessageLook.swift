//! How the messages of a conversation are laid out, as the person chose it, and how that is stored.

public struct MessageLook: Equatable, Sendable {
    public enum Spacing: String, CaseIterable, Sendable {
        case compact, normal, comfortable
        /// As close as it gets, and without pictures of people.
        case extraCompact
    }

    public var spacing = Spacing.normal
    /// Whether messages that follow one another share their author's name.
    public var groupsMessages = true
    public var showsTimes = true
    /// Asked for; whether there are any is `hasAvatars`.
    public var showsAvatars = true

    public init() {}

    public var hasAvatars: Bool { showsAvatars && spacing != .extraCompact }

    /// In points, from one group of messages to the next.
    public var gapAboveGroup: Double {
        switch spacing {
        case .compact: 8
        case .normal: 14
        case .comfortable: 20
        case .extraCompact: 6
        }
    }

    /// In points, above and below what a message says.
    public var rowPadding: Double {
        switch spacing {
        case .compact, .extraCompact: 0
        case .normal: 1
        case .comfortable: 2
        }
    }
}

extension MessageLook {
    /// As a property list. The names in it stay as they are once a version is out.
    var stored: [String: Any] {
        [
            "spacing": spacing.rawValue, "groups": groupsMessages, "times": showsTimes,
            "avatars": showsAvatars,
        ]
    }

    /// What is missing or is something else keeps its default.
    init(stored: [String: Any]) {
        spacing = (stored["spacing"] as? String).flatMap(Spacing.init(rawValue:)) ?? spacing
        groupsMessages = stored["groups"] as? Bool ?? groupsMessages
        showsTimes = stored["times"] as? Bool ?? showsTimes
        showsAvatars = stored["avatars"] as? Bool ?? showsAvatars
    }
}
