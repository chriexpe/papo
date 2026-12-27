//! What people show in the call that runs: whose camera and whose screen there are, which one stands
//! out, and which ones the server sends here. Where they are on the screen is `CallStage`'s.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class CallVideos {
    /// Everybody's, those of the account's own person too. In the order of the people, a screen before
    /// the camera of whoever shares it.
    public private(set) var tiles: [FfiTileKey] = []
    /// The one to show where there is room for one: what the person pinned, else a screen, else the
    /// camera of who talks or did. Never their own. Nil only while nobody else shows anything.
    public private(set) var featured: FfiTileKey?
    /// What the person holds on to. Nobody who talks takes its place.
    public private(set) var pinned: FfiTileKey?

    /// The person asked for the one that stands out while they read.
    private var isAskedFor = false
    /// The screen that they want away while they read.
    private var folded: FfiTileKey?

    @ObservationIgnored let talkers: FfiTalkers
    private let client: FfiClient
    @ObservationIgnored private let spotlight = FfiSpotlight()
    @ObservationIgnored private var call: FfiActiveCallView?
    /// The call that they are in. Another one also for the next call in the same place.
    public private(set) var attempt: Attempt?
    @ObservationIgnored private var others: [FfiTileKey] = []
    @ObservationIgnored private var nextLook: Task<Void, Never>?
    /// What each place on the screen shows, the places in the order in which they came.
    @ObservationIgnored private var wanted: [(viewer: ObjectIdentifier, tiles: [FfiTileKey])] = []
    @ObservationIgnored private var received: [FfiTileKey] = []

    /// `talkers` are those of the call's people, which hear of a change first.
    init(client: FfiClient, talkers: FfiTalkers) {
        (self.client, self.talkers) = (client, talkers)
    }

    isolated deinit { nextLook?.cancel() }

    /// Holds on to this one, or lets go of the one that is held.
    public func pin(_ tile: FfiTileKey?) {
        pinned = tile
        look()
    }

    /// The one that shows over a conversation: a screen by itself until it is folded away, a camera only
    /// when the person asked for it.
    public var besideMessages: FfiTileKey? {
        guard let featured else { return nil }
        let comesByItself = featured.kind == .screen && featured != folded
        return isAskedFor || comesByItself ? featured : nil
    }

    public func unfoldBesideMessages() {
        (isAskedFor, folded) = (true, nil)
    }

    public func foldBesideMessages() {
        (isAskedFor, folded) = (false, featured)
    }

    /// Has the server send these to a place that shows them, for as long as it says nothing else. What
    /// no place shows is not sent.
    public func show(_ tiles: [FfiTileKey], in viewer: AnyObject) {
        let viewer = ObjectIdentifier(viewer)
        if let index = wanted.firstIndex(where: { $0.viewer == viewer }) {
            wanted[index].tiles = tiles
        } else {
            wanted.append((viewer, tiles))
        }
        wanted.removeAll { $0.tiles.isEmpty }
        receive()
    }

    func show(_ call: FfiActiveCallView, people: [FfiCallPerson]) {
        let attempt = call.data().id
        if attempt != self.attempt {
            clear()
            self.attempt = attempt
        }
        self.call = call
        let tiles = people.flatMap(\.tiles)
        if self.tiles != tiles { self.tiles = tiles }
        others = people.filter { !$0.isYou }.flatMap(\.tiles)
        look()
        receive()
    }

    func clear() {
        nextLook?.cancel()
        (call, others, received) = (nil, [], [])
        if attempt != nil { attempt = nil }
        if !tiles.isEmpty { tiles = [] }
        if pinned != nil { pinned = nil }
        if featured != nil { featured = nil }
        if isAskedFor { isAskedFor = false }
        if folded != nil { folded = nil }
    }

    private func look() {
        guard let call else { return }
        let nextChange = spotlight.observe(active: call, talkers: talkers)
        if let pinned, !others.contains(pinned) { self.pinned = nil }
        let featured = pinned ?? chosen
        if self.featured != featured { self.featured = featured }
        nextLook?.cancel()
        nextLook = nextChange.map { delay in
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(delay))
                if !Task.isCancelled { self?.look() }
            }
        }
    }

    /// When the SDK names none, the last one stays.
    private var chosen: FfiTileKey? {
        if let named = try? spotlight.snapshot(onStage: others).featured { return named }
        if let featured, others.contains(featured) { return featured }
        return others.first { $0.kind == .screen } ?? others.first
    }

    private func receive() {
        guard attempt != nil else { return }
        var now: [FfiTileKey] = []
        for tile in wanted.flatMap(\.tiles) where others.contains(tile) && !now.contains(tile) {
            now.append(tile)
        }
        guard now != received, let handle = client.activeCall() else { return }
        let targets = now.map { FfiVideoTarget(userId: $0.userId, kind: $0.kind) }
        // Refused only by a call that is over, and the next one starts from nothing.
        if (try? handle.setVideoInterest(targets: targets)) != nil { received = now }
    }
}

extension FfiCallPerson {
    /// Whether `tile` is their own screen, of which nobody sends them a picture.
    public func isOwnScreen(_ tile: FfiTileKey) -> Bool {
        isYou && tile.userId == userId && tile.kind == .screen
    }

    /// The place of their camera, which shows their picture while it is off.
    public var ownTile: FfiTileKey { FfiTileKey(userId: userId, kind: .camera) }

    /// What they show.
    var tiles: [FfiTileKey] {
        var tiles: [FfiTileKey] = []
        if sharesScreen { tiles.append(FfiTileKey(userId: userId, kind: .screen)) }
        if showsCamera { tiles.append(ownTile) }
        return tiles
    }
}
