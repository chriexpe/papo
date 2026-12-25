//! A conversation on a screen that draws it as a real list would, for tests.

import PapoFFI

@testable import PapoModel

/// Stands in for the list on screen: it shows ten rows, and says so once for each image it draws
/// and each time it scrolls, as a real one does.
@MainActor
final class DrawnScreen {
    enum Edge {
        case oldest, newest
        /// This message on top, wherever its row moves to.
        case message(String)
    }

    private let window: ConversationWindow
    private var edge = Edge.newest
    private var drawnRevision: Int?

    init(_ window: ConversationWindow) {
        self.window = window
    }

    /// Draws every image until the task is cancelled.
    func draw() async {
        while !Task.isCancelled {
            if let image = window.timeline.image, image.revision != drawnRevision {
                show(image)
            }
            await Task.yield()
        }
    }

    func scroll(to edge: Edge) {
        self.edge = edge
        if let image = window.timeline.image { show(image) }
    }

    private func show(_ image: TimelineImage) {
        drawnRevision = image.revision
        let count = image.rows.count
        let first =
            switch edge {
            case .oldest: 0
            case .newest: max(0, count - 10)
            case .message(let id): image.rows.firstIndex { $0.id == .message(id) } ?? 0
            }
        let shown = first..<min(first + 10, count)
        window.rowsShown(shown, seen: image.rows[shown].compactMap(\.message?.id), of: image)
    }
}

extension FfiSession {
    /// Opens a conversation as `withConversation` does, with a screen that draws it.
    @MainActor
    func withDrawnConversation(
        _ channel: String, at place: ConversationPlace = .lastRead,
        body: @MainActor (ConversationWindow, DrawnScreen) async throws -> Void
    ) async throws {
        try await withConversation(channelId: channel, at: place, config: .test) {
            window in
            let following = Task { try await window.follow() }
            try await eventually { !window.timeline.messageIds.isEmpty }
            let screen = DrawnScreen(window)
            let drawing = Task { await screen.draw() }
            // It takes a whole core, which the other tests would miss after a body that failed.
            defer { drawing.cancel() }
            try await body(window, screen)
            following.cancel()
            try await following.value
        }
    }
}
