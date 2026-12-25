//! A window's rows, ready to draw. They are read from the SDK's payloads away from the main
//! thread, so that a page of history never holds up scrolling.

import PapoFFI

public struct TimelineRow: Identifiable, Sendable {
    public let id: TimelineRowID
    public let content: Content
    /// Another one each time that the SDK hands the row over.
    private let handover = Handover()

    private final class Handover: Sendable {}

    public enum Content: Sendable {
        case message(MessageRow)
        /// A day heading, in days since 1 January 1970.
        case day(Int64)
        /// What `id` says is all there is: a gap, a page being loaded, the unread mark.
        case marker
    }

    public var message: MessageRow? {
        if case .message(let message) = content { message } else { nil }
    }

    /// Whether the SDK said nothing new about the row in between.
    func isUnchanged(since other: TimelineRow) -> Bool { handover === other.handover }
}

/// Makes the rows of one window.
struct TimelineRowReader: Sendable {
    private let session: FfiSession
    private let userId: String
    private let unsentFiles: UnsentFiles

    init(_ session: FfiSession) {
        self.session = session
        userId = session.account().userId
        unsentFiles = UnsentFiles(session)
    }

    @concurrent
    func rows(_ items: [FfiTimelineItem]) async -> [TimelineRow] {
        await items.mapInOrder(row)
    }

    @concurrent
    func edits(_ diffs: [FfiTimelineDiff]) async -> [SdkListEdit<TimelineRow>] {
        await diffs.mapInOrder { await $0.listEdit.map(row) }
    }

    private func row(_ item: FfiTimelineItem) async -> TimelineRow {
        TimelineRow(id: item.rowID, content: await content(item))
    }

    private func content(_ item: FfiTimelineItem) async -> TimelineRow.Content {
        switch item {
        case .message(let id, let message, let content, let reply, let pending):
            // Refused only once the session is closed, when nothing needs to stand out.
            let attention = try? session.messageAttention(message: message, reply: reply)
            return .message(
                MessageRow(
                    id: id, message: message, content: content, reply: reply, pending: pending,
                    userId: userId, attention: attention))
        case .localEcho(_, let operation, let reply):
            let files = await unsentFiles.files(of: operation)
            return MessageRow(unsent: operation, files: files, reply: reply, userId: userId)
                .map(TimelineRow.Content.message) ?? .marker
        case .date(let day, _):
            return .day(day)
        case .unread, .gap, .loading, .unsupported:
            return .marker
        }
    }
}

extension [TimelineRow] {
    /// Whether the message at `index` goes on in the group of the message above it. The unread
    /// mark between two messages does not part them; `divider` does, the message that the reader's
    /// "New messages" line is held above.
    public func continuesGroup(at index: Int, divider: String? = nil) -> Bool {
        guard let message = self[index].message, message.id != divider else { return false }
        let above = self[..<index].last { $0.id != .unread }
        return above?.message.map(message.continues) ?? false
    }
}
