//! Where the people of a call are on its page while somebody shows something: all side by side, or one
//! large with two under it, and the rest in a row of faces. Who gets a place and how the places fill
//! the room are the SDK's rules.

public import Foundation
public import Observation
public import PapoFFI

@MainActor
@Observable
public final class CallStage {
    /// What the arrangement goes by.
    public struct Facts: Equatable {
        /// The account's own person last.
        public var people: [FfiCallPerson]
        public var tiles: [FfiTileKey]
        public var featured: FfiTileKey?
        public var pinned: FfiTileKey?
        /// Width by height of the pictures that arrived.
        public var shapes: [FfiTileKey: Double]
        /// In points, with the room for the faces.
        public var room: CGSize
        /// Whether something else is always beside the faces, so that their row stays without them.
        public var keepsFacesRow: Bool
        /// The call that they are in.
        var attempt: Attempt?
        /// How many pictures the server sends at once.
        public var received: Int

        @MainActor
        public init(
            people: [FfiCallPerson], videos: CallVideos, shapes: [FfiTileKey: Double],
            room: CGSize, keepsFacesRow: Bool, received: Int
        ) {
            (self.people, self.shapes) = (people, shapes)
            (self.room, self.keepsFacesRow, self.received) = (room, keepsFacesRow, received)
            (tiles, featured, pinned) = (videos.tiles, videos.featured, videos.pinned)
            attempt = videos.attempt
        }

        init(
            people: [FfiCallPerson], featured: FfiTileKey?, room: CGSize,
            keepsFacesRow: Bool = false
        ) {
            (self.people, self.featured, self.room) = (people, featured, room)
            self.keepsFacesRow = keepsFacesRow
            (tiles, shapes, received) = (people.flatMap(\.tiles), [:], 6)
        }

        /// Theirs is to be read, and needs the room.
        fileprivate var showsScreenOfOthers: Bool {
            tiles.contains { tile in
                tile.kind == .screen && !people.contains { $0.isOwnScreen(tile) }
            }
        }
    }

    /// One person's camera, or their picture while it is off, or their screen. Of the own screen there is
    /// no picture: it would show itself.
    public struct Place: Equatable, Identifiable {
        public let id: FfiTileKey
        public let person: FfiCallPerson
        /// From the top left of the room.
        public let frame: CGRect
    }

    /// Empty while nobody shows anything.
    public private(set) var places: [Place] = []
    /// The one of `places` that is large, or nil when all are alike.
    public private(set) var spotlit: FfiTileKey?
    /// Those without a place, for the row of faces at the foot of the room.
    public private(set) var faces: [FfiCallPerson] = []

    public static let gap = 8.0
    /// The height of the row of faces.
    public static let facesHeight = 40.0
    /// Of the places under the large one, or beside it in a room that is wider than high, and how many
    /// there are.
    private static let underHeight = 132.0
    private static let besideWidth = 200.0
    private static let underCount = 2
    /// Side by side as long as every place is this high.
    private static let comfortableHeight = 120.0
    /// The same when the person asked for it.
    private static let smallestHeight = 96.0

    private enum Choice {
        case automatic, sideBySide
        /// Starts with this one and goes on to who talks: as soon as `whileFeatured` is not the
        /// featured one any more.
        case oneLarge(start: FfiTileKey, whileFeatured: FfiTileKey?)
    }

    @ObservationIgnored private let talkers: FfiTalkers
    @ObservationIgnored private let slots = FfiCallSlots()
    @ObservationIgnored private var numbers: [FfiTileKey: UInt64] = [:]
    @ObservationIgnored private var choice = Choice.automatic
    @ObservationIgnored private var facts: Facts?
    @ObservationIgnored private var nextLook: Task<Void, Never>?

    public convenience init(of videos: CallVideos) {
        self.init(talkers: videos.talkers)
    }

    init(talkers: FfiTalkers) {
        self.talkers = talkers
    }

    isolated deinit { nextLook?.cancel() }

    public func arrange(_ facts: Facts) {
        // What the person chose was for the call before.
        if let last = self.facts, last.attempt != facts.attempt { choice = .automatic }
        self.facts = facts
        nextLook?.cancel()
        guard !facts.tiles.isEmpty, facts.room.width > 0, facts.room.height > 0 else {
            return set(places: [], spotlit: nil, faces: [])
        }
        if prefersSideBySide(facts), let tiles = sideBySide(facts) {
            let faces = facts.people.filter { !tiles.contains($0.ownTile) }
            let frames = Self.frames(
                of: tiles, facts, in: Self.room(facts, hasFaces: !faces.isEmpty))
            set(places: places(tiles, frames, facts), spotlit: nil, faces: faces)
        } else if let large = large(facts) {
            arrange(facts, around: large)
        }
    }

    /// From all alike to this one large, and back.
    public func press(_ tile: FfiTileKey) {
        guard let facts else { return }
        if spotlit != nil {
            choice = .sideBySide
        } else {
            // The own camera is never the large one.
            let isOwn = facts.people.contains { $0.isYou && $0.userId == tile.userId }
            guard let start = isOwn ? facts.featured : tile else { return }
            choice = .oneLarge(start: start, whileFeatured: facts.featured)
        }
        arrange(facts)
    }

    // MARK: All alike

    private func prefersSideBySide(_ facts: Facts) -> Bool {
        if facts.featured == nil { return true }
        if facts.pinned != nil { return false }
        return switch choice {
        case .automatic: facts.tiles.count > 1 && !facts.showsScreenOfOthers
        case .sideBySide: true
        case .oneLarge: false
        }
    }

    /// Who gets a place there, or nil when they would be too small.
    private func sideBySide(_ facts: Facts) -> [FfiTileKey]? {
        let everybody = facts.people.flatMap { person in
            person.tiles + (person.showsCamera ? [] : [person.ownTile])
        }
        if facts.tiles.count <= facts.received,
            height(of: everybody, facts, hasFaces: false) >= Self.comfortableHeight
        {
            return place(everybody, facts, room: everybody.count)
        }
        let earners = earners(facts, without: nil)
        let room = min(earners.count, facts.received)
        let shown = Array(earners.prefix(room))
        if height(of: shown, facts, hasFaces: true) >= Self.comfortableHeight {
            return place(earners, facts, room: room)
        }
        // Nobody else shows anything, or the person wants it so.
        guard facts.featured == nil || isChosenSideBySide else { return nil }
        let fitting = (1...max(1, room)).last { count in
            height(of: Array(shown.prefix(count)), facts, hasFaces: true) >= Self.smallestHeight
        }
        return place(earners, facts, room: fitting ?? 1)
    }

    private var isChosenSideBySide: Bool {
        if case .sideBySide = choice { true } else { false }
    }

    private func height(of tiles: [FfiTileKey], _ facts: Facts, hasFaces: Bool) -> Double {
        Self.frames(of: tiles, facts, in: Self.room(facts, hasFaces: hasFaces))
            .map { Double($0.height) }.min() ?? 0
    }

    // MARK: One large

    private func large(_ facts: Facts) -> FfiTileKey? {
        guard facts.pinned == nil, case .oneLarge(let start, let whileFeatured) = choice,
            facts.featured == whileFeatured, facts.tiles.contains(start)
        else { return facts.featured }
        return start
    }

    private func arrange(_ facts: Facts, around large: FfiTileKey) {
        if let spotlit, spotlit != large, facts.tiles.contains(spotlit) {
            // Whoever was large goes where the new one was, and nobody else moves.
            slots.handOver(from: number(large), to: number(spotlit))
        }
        let under = place(
            earners(facts, without: large), facts, room: min(Self.underCount, facts.received - 1))
        let shown = [large] + under
        let faces = facts.people.filter { !shown.contains($0.ownTile) }
        let room = Self.room(facts, hasFaces: !faces.isEmpty)
        let frames =
            facts.room.width > facts.room.height
            ? Self.frames(of: large, beside: under, facts, in: room)
            : Self.frames(of: large, over: under, facts, in: room)
        set(places: places(shown, frames, facts), spotlit: large, faces: faces)
    }

    private static func frames(
        of large: FfiTileKey, over under: [FfiTileKey], _ facts: Facts, in room: CGSize
    ) -> [CGRect] {
        let underRoom = under.isEmpty ? 0 : underHeight + gap
        let largeRoom = CGSize(width: room.width, height: max(0, room.height - underRoom))
        var frames = frames(of: [large], facts, in: largeRoom)
        let height = frames.first?.height ?? 0
        // Both against each other in the middle, so that no bars come between them.
        let top = ((room.height - height - underRoom) / 2).rounded(.down)
        frames = frames.map { $0.offsetBy(dx: 0, dy: top - $0.minY) }
        let lower = Self.frames(
            of: under, facts, in: CGSize(width: room.width, height: underHeight))
        return frames + lower.map { $0.offsetBy(dx: 0, dy: top + height + gap) }
    }

    private static func frames(
        of large: FfiTileKey, beside others: [FfiTileKey], _ facts: Facts, in room: CGSize
    ) -> [CGRect] {
        let besideRoom = others.isEmpty ? 0 : besideWidth + gap
        let largeRoom = CGSize(width: max(0, room.width - besideRoom), height: room.height)
        var frames = frames(of: [large], facts, in: largeRoom)
        let width = frames.first?.width ?? 0
        let left = ((room.width - width - besideRoom) / 2).rounded(.down)
        frames = frames.map { $0.offsetBy(dx: left - $0.minX, dy: 0) }
        let right = Self.frames(
            of: others, facts, in: CGSize(width: besideWidth, height: room.height))
        return frames + right.map { $0.offsetBy(dx: left + width + gap, dy: 0) }
    }

    // MARK: Places

    /// Who may have a place: whoever shows something, and those who talk without a camera.
    private func earners(_ facts: Facts, without large: FfiTileKey?) -> [FfiTileKey] {
        let voices = facts.people.filter { !$0.showsCamera && holdsAPlace($0) }.map(\.ownTile)
        return (facts.tiles + voices).filter { $0 != large }
    }

    private func holdsAPlace(_ person: FfiCallPerson) -> Bool {
        switch try? slots.voiceHold(talkers: talkers, userId: person.userId) {
        case .talking: true
        // Somebody who was quiet again before they got one gets none.
        case .until: slots.holds(key: number(person.ownTile))
        case .gone, nil: false
        }
    }

    private func place(_ tiles: [FfiTileKey], _ facts: Facts, room: Int) -> [FfiTileKey] {
        let own = facts.people.first(where: \.isYou)?.userId
        let talks = Set(facts.people.filter(holdsAPlace).map(\.userId))
        let contenders = tiles.map { tile in
            let kind: FfiSlotKind =
                if tile.kind == .screen {
                    .share
                } else if facts.tiles.contains(tile) {
                    .camera
                } else {
                    talks.contains(tile.userId) && room < tiles.count ? .voice : .anyone
                }
            return FfiSlotContender(
                key: number(tile), userId: tile.userId, kind: kind, yours: tile.userId == own)
        }
        let placed = try? slots.place(
            contenders: contenders, room: UInt32(max(0, room)), talkers: talkers)
        lookAgain(in: placed?.nextChangeMs)
        let byNumber = Dictionary(uniqueKeysWithValues: tiles.map { (number($0), $0) })
        return placed?.keys.compactMap { byNumber[$0] } ?? []
    }

    /// The SDK wants a number for each place.
    private func number(_ tile: FfiTileKey) -> UInt64 {
        if let number = numbers[tile] { return number }
        let number = UInt64(numbers.count)
        numbers[tile] = number
        return number
    }

    private func lookAgain(in delay: UInt64?) {
        guard let delay else { return }
        nextLook?.cancel()
        nextLook = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, let self, let facts else { return }
            arrange(facts)
        }
    }

    private func places(_ tiles: [FfiTileKey], _ frames: [CGRect], _ facts: Facts) -> [Place] {
        zip(tiles, frames).compactMap { tile, frame in
            facts.people.first { $0.userId == tile.userId }
                .map { Place(id: tile, person: $0, frame: frame) }
        }
    }

    private func set(places: [Place], spotlit: FfiTileKey?, faces: [FfiCallPerson]) {
        if self.places != places { self.places = places }
        if self.spotlit != spotlit { self.spotlit = spotlit }
        if self.faces != faces { self.faces = faces }
    }

    private static func room(_ facts: Facts, hasFaces: Bool) -> CGSize {
        let faces = hasFaces || facts.keepsFacesRow ? facesHeight + gap : 0
        return CGSize(width: facts.room.width, height: max(0, facts.room.height - faces))
    }

    private static func frames(of tiles: [FfiTileKey], _ facts: Facts, in room: CGSize) -> [CGRect]
    {
        let shapes = tiles.map { callTileAspect(picture: facts.shapes[$0].map { Float($0) }) }
        let layout = callTileLayout(
            aspects: shapes, width: Float(room.width), height: Float(room.height), gap: Float(gap))
        return layout.places.map {
            CGRect(
                x: Double($0.x), y: Double($0.y), width: Double($0.width), height: Double($0.height)
            )
        }
    }
}
