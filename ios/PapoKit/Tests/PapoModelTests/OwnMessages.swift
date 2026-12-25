//! Messages of the test's own account in an open conversation, for tests that do something with them.

import Testing

@testable import PapoModel

extension ConversationWindow {
    func message(_ id: String) -> MessageRow? {
        timeline.image?.rows.lazy.compactMap(\.message).first { $0.id == id }
    }

    var newestMessage: MessageRow? { timeline.image?.rows.last?.message }

    /// Sends what `composer` holds and gives its row once the server has it.
    func arrival(from composer: Composer) async throws -> MessageRow {
        let before = newestMessage?.id
        composer.send()
        @MainActor func arrived() -> MessageRow? {
            newestMessage.flatMap { $0.isOwn && $0.pending == nil && $0.id != before ? $0 : nil }
        }
        try await eventually { arrived() != nil }
        return try #require(arrived())
    }

    /// Writes a message with `composer` and gives its row once the server has it.
    func arrival(of text: String, from composer: Composer) async throws -> MessageRow {
        composer.editText { $0.edit(to: text) }
        return try await arrival(from: composer)
    }
}
