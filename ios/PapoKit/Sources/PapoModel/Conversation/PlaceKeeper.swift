//! Where the reader is in a conversation, kept on this device so that it can open there again: how a
//! place is told apart, and when it is saved. Opening there is `ConversationVisit`'s.

public import PapoFFI

extension FfiReadingPosition {
    /// The first message of which something shows, by its upper edge: that many whole points below
    /// where the list begins to show, or above it when it is negative. Nil without a message.
    ///
    /// `places` go from top to bottom, and `visible` is counted as they are. Of its upper end something
    /// lies over the first `above`, and what is only there does not show.
    public init?(of places: [RowPlace], visible: Range<Double>, coveredAbove above: Double) {
        for place in places
        where place.bottom > visible.lowerBound + above && place.top < visible.upperBound {
            guard case .message(let messageId) = place.id else { continue }
            self.init(
                messageId: messageId,
                offsetUnits: Int64((place.top - visible.lowerBound).rounded()))
            return
        }
        return nil
    }
}

/// Saves the place of one conversation's reader once it rests, and not again while it stays the same.
@MainActor
final class PlaceKeeper {
    private let session: FfiSession
    private let channelId: String
    private let pause: Duration

    /// What this device has, as far as is known. Nil is the newest message.
    private lazy var kept = try? session.readingPosition(channelId: channelId)
    private lazy var place = kept
    private var moves = 0
    private var resting: Task<Void, Never>?
    private var saving: Task<Void, Never>?

    /// `pause` is how long the reader has to stay somewhere.
    init(session: FfiSession, channelId: String, pause: Duration = .seconds(2)) {
        self.session = session
        self.channelId = channelId
        self.pause = pause
    }

    /// The reader is at `place` now, or at the newest message without one. It can be called for every
    /// step on the way.
    func moved(to place: FfiReadingPosition?) {
        guard place != self.place else { return }
        self.place = place
        moves += 1
        guard resting == nil else { return }
        resting = Task {
            var before: Int
            repeat {
                before = moves
                guard (try? await Task.sleep(for: pause)) != nil else { return }
            } while before != moves
            resting = nil
            saveNow()
        }
    }

    /// Without waiting, since the reader leaves, or the app, which may not come back from the
    /// background. What has begun is finished also when nobody waits.
    func saveNow() {
        resting?.cancel()
        resting = nil
        guard place != kept else { return }
        kept = place
        saving = Task { [session, channelId, place, earlier = saving] in
            // One after the other, or an earlier place could be the one that stays.
            await earlier?.value
            // Without it the conversation opens where the reader was before.
            try? await session.saveReadingPosition(channelId: channelId, position: place)
        }
    }
}
