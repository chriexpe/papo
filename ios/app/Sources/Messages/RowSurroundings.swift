//! What everything inside a message's row can know of the message without being handed it. A cell of
//! the list inherits nothing from the page, so `MessageRowView` says it itself.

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
}
