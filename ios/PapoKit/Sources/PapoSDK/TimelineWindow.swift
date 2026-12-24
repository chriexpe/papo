//! How long an SDK conversation window lives: as long as the work that uses it.

public import PapoFFI

extension FfiSession {
    /// Opens a window on a channel, lends it to `body` and releases it afterwards.
    ///
    /// Throws `CancellationError`, without calling `body`, when the task was cancelled while the
    /// window opened. Otherwise throws what opening it or `body` threw.
    @MainActor
    public func withTimeline<Result>(
        channelId: String,
        opening: FfiTimelineOpen,
        config: FfiTimelineConfig,
        body: @MainActor (FfiTimeline) async throws -> Result
    ) async throws -> Result {
        try await withReleased(
            open: {
                try await openTimeline(channelId: channelId, opening: opening, config: config)
            },
            release: { $0.release() },
            body: body
        )
    }
}
