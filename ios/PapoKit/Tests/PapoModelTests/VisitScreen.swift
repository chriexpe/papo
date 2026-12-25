//! A visit on a screen that draws it as a real list would, for tests.

import PapoFFI

@testable import PapoModel

/// Stands in for the list on screen: it opens where the visit says, and goes where it is sent at
/// once.
@MainActor
final class VisitScreen {
    enum Place: Equatable {
        case oldest
        case at(ListPlace)
    }

    /// What the list shows from.
    private(set) var place = Place.at(.newest) {
        didSet { draw() }
    }

    /// How many rows it shows. Fewer with a keyboard under them.
    var rowsThatFit = 10 {
        didSet { draw() }
    }

    /// Whether the list opened. Scrolling it before that leads nowhere.
    var hasDrawn: Bool { drawnRevision != nil }

    /// Whether there was a moment without rows since the first ones came.
    private(set) var wasEverEmpty = false

    private let visit: ConversationVisit
    private var window: ConversationWindow?
    private var drawnRevision: Int?
    /// The last one that it made.
    private var made: ListMove?

    init(_ visit: ConversationVisit) {
        self.visit = visit
    }

    /// As the reader does by hand.
    func scroll(to place: Place) {
        visit.movedByHand()
        self.place = place
    }

    /// Draws every image until the task is cancelled.
    func run() async {
        while !Task.isCancelled {
            if let stage = visit.stage {
                if stage.window !== window {
                    window = stage.window
                    drawnRevision = nil
                    made = nil
                    place = .at(stage.opening)
                } else if let move = visit.move, move != made {
                    made = move
                    place = .at(move.place)
                } else if window?.timeline.image?.revision != drawnRevision {
                    draw()
                }
            }
            if window != nil, window?.timeline.image == nil { wasEverEmpty = true }
            await Task.yield()
        }
    }

    private func draw() {
        guard let window, let image = window.timeline.image else { return }
        drawnRevision = image.revision
        let count = image.rows.count
        let first =
            switch place {
            case .oldest: 0
            case .at(let place):
                min(
                    place.messageId.map { id in
                        image.rows.firstIndex { $0.id == .message(id) } ?? 0
                    } ?? count,
                    max(0, count - rowsThatFit))
            }
        let places = image.rows.enumerated().map { index, row in
            RowPlace(index: index, id: row.id, top: Double(index), bottom: Double(index + 1))
        }
        let visible = Double(first)..<Double(first + rowsThatFit)
        let shown = ShownRows(of: places, visible: visible, coveredAbove: 0, coveredBelow: 0)
        visit.drew(
            image, shown, atEnd: first + rowsThatFit >= count, after: made, in: window)
        visit.stands(
            at: FfiReadingPosition(of: places, visible: visible, coveredAbove: 0), after: made,
            in: window)
    }
}

/// Visits a conversation on a drawn screen that nothing covers, until `body` returns.
@MainActor
func withVisit(
    _ session: FfiSession, _ channel: String, at goal: ConversationGoal? = nil,
    opensAtNewest: Bool = true, isWatched: Bool = true,
    body: @MainActor (ConversationVisit, VisitScreen) async throws -> Void
) async throws {
    let visit = ConversationVisit(
        session: session, channelId: channel, at: goal, opensAtNewest: opensAtNewest,
        config: .test)
    visit.isWatched = isWatched
    let staying = Task { await visit.stay() }
    let screen = VisitScreen(visit)
    let drawing = Task { await screen.run() }
    let outcome: Swift.Result<Void, any Error>
    do {
        outcome = .success(try await body(visit, screen))
    } catch {
        outcome = .failure(error)
    }
    drawing.cancel()
    staying.cancel()
    await drawing.value
    await staying.value
    try outcome.get()
}
