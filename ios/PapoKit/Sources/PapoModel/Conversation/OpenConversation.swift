//! Opening a window on a conversation at the right place, once the account may read it, and
//! releasing it when the work that uses it ends.

import Foundation
public import PapoFFI

/// Where in a conversation to open.
public enum ConversationPlace: Equatable, Sendable {
    /// Where the reader left it on this device, else the newest message.
    case lastRead
    case newest
    /// An exact message, such as a search result, a pin or the original of a reply.
    case message(FfiHistoryCursor)
    /// As `message`, for one whose history this device has already.
    case messageId(String)
    /// A message that this device may not have, such as a notification's: together with the newest
    /// ones when it is not far from them, and at the newest one when it is not found.
    case messageIfFound(String)
}

extension FfiSession {
    /// Opens a window on a conversation, lends it to `body` and releases it afterwards.
    ///
    /// Waits while the account's access is not known yet, as right after starting, and starts over
    /// when the connection is replaced meanwhile. A saved place that is gone opens at the newest
    /// message. Throws `CancellationError`, without calling `body`, when the task was cancelled
    /// meanwhile; otherwise what the SDK or `body` threw.
    @MainActor
    public func withConversation<Result>(
        channelId: String,
        at place: ConversationPlace = .lastRead,
        config: FfiTimelineConfig = .conversation,
        body: @MainActor (ConversationWindow) async throws -> Result
    ) async throws -> Result {
        try await withReleased(
            open: {
                try await whenAllowed(channelId: channelId) {
                    try await open(channelId: channelId, at: place, config: config)
                }
            },
            release: { $0.window.release() },
            body: { opened in
                try await body(
                    ConversationWindow(
                        opened.window, of: self, isLive: opened.isLive, anchor: opened.anchor))
            }
        )
    }

    /// Opens something of a conversation, waiting and starting over as `withConversation` says.
    @MainActor
    func whenAllowed<Opened: Sendable>(
        channelId: String, open: @MainActor () async throws -> Opened
    ) async throws -> Opened {
        // Subscribed before the first attempt, so that no change between the two is missed.
        let access = try observeCapabilities(channelId: channelId)
        defer { access.cancel() }
        while true {
            let connection = generation()
            do {
                return try await open()
            } catch FfiTimelineError.History(.unverified), FfiTimelineError.History(.accessUnknown)
            {
                guard try await access.nextUnlessCancelled() != nil else {
                    try Task.checkCancellation()
                    throw FfiTimelineError.Closed(reason: .accountClosed)
                }
            } catch  where generation() != connection {
                // That ends the opening with one of several errors, none of them about the
                // conversation. Every further turn takes yet another connection.
                try Task.checkCancellation()
            }
        }
    }

    private func open(
        channelId: String, at place: ConversationPlace, config: FfiTimelineConfig
    ) async throws -> OpenedWindow {
        func open(_ opening: FfiTimelineOpen) async throws -> FfiTimeline {
            try await openTimeline(channelId: channelId, opening: opening, config: config)
        }
        func open(at messageId: String, saved: FfiReadingPosition?) async throws -> OpenedWindow {
            do {
                do {
                    let window = try await open(.liveAt(messageId: messageId))
                    return OpenedWindow(window: window, isLive: true, anchor: saved)
                } catch FfiTimelineError.AnchorTooFar {
                    let window = try await open(.focusedAt(messageId: messageId))
                    return OpenedWindow(window: window, isLive: false, anchor: saved)
                }
            } catch FfiTimelineError.AnchorDeleted, FfiTimelineError.FocusMissing {
                return OpenedWindow(window: try await open(.live), isLive: true)
            }
        }
        switch place {
        case .newest:
            return OpenedWindow(window: try await open(.live), isLive: true)
        case .message(let cursor):
            return OpenedWindow(window: try await open(.focused(cursor: cursor)), isLive: false)
        case .messageId(let id):
            return OpenedWindow(window: try await open(.focusedAt(messageId: id)), isLive: false)
        case .messageIfFound(let id):
            return try await open(at: id, saved: nil)
        case .lastRead:
            guard let saved = try readingPosition(channelId: channelId) else {
                return OpenedWindow(window: try await open(.live), isLive: true)
            }
            return try await open(at: saved.messageId, saved: saved)
        }
    }
}

/// A window as the SDK gave it, which a fallback can make different from what was asked for.
private struct OpenedWindow: Sendable {
    let window: FfiTimeline
    let isLive: Bool
    var anchor: FfiReadingPosition?
}

extension FfiTimelineConfig {
    /// Pages of 50 as on the other clients, with days in this device's time zone.
    public static var conversation: FfiTimelineConfig {
        FfiTimelineConfig(
            pageSize: 50,
            subscriberCapacity: 64,
            timeZone: FfiTimeZone(.current))
    }
}

extension FfiTimeZone {
    /// A zone that is only an offset, such as "GMT-0300", has no name in the SDK's rules.
    init(_ zone: TimeZone) {
        self =
            if TimeZone.knownTimeZoneIdentifiers.contains(zone.identifier) {
                .iana(name: zone.identifier)
            } else {
                .fixed(secondsEast: Int32(zone.secondsFromGMT()))
            }
    }
}
