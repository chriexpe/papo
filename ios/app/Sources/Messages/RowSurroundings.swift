//! What everything inside a message's row can know of the message without being handed it. A cell of
//! the list inherits nothing from the page, so the list's row and `MessageRowView` say it themselves.

import PapoFFI
import SwiftUI

private nonisolated struct MessageIDKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

private nonisolated struct PlaysMediaKey: EnvironmentKey {
    static let defaultValue = true
}

private nonisolated struct ListMotionKey: EnvironmentKey {
    static let defaultValue: ListMotion? = nil
}

private nonisolated struct StarredMessageKey: EnvironmentKey {
    static let defaultValue: FfiMessage? = nil
}

extension EnvironmentValues {
    /// The message whose row this is, by its lasting ID. Nil outside of one.
    nonisolated var messageId: String? {
        get { self[MessageIDKey.self] }
        set { self[MessageIDKey.self] = newValue }
    }

    /// False where a message is only shown again, while its own row may be playing.
    nonisolated var playsMedia: Bool {
        get { self[PlaysMediaKey.self] }
        set { self[PlaysMediaKey.self] = newValue }
    }

    /// When what is in the list may move. Nil outside of one, where nothing does.
    nonisolated var listMotion: ListMotion? {
        get { self[ListMotionKey.self] }
        set { self[ListMotionKey.self] = newValue }
    }
    /// The message whose GIFs get a star. Nil where a message is only shown again.
    nonisolated var starredMessage: FfiMessage? {
        get { self[StarredMessageKey.self] }
        set { self[StarredMessageKey.self] = newValue }
    }
}
