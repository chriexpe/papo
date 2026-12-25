//! What someone's profile says beyond their name and roles, for as long as it is on screen. The SDK
//! drops a profile when the person takes another name or picture, so this reads it again then and
//! shows what it said last until the new one is there.

public import Observation
public import PapoFFI

/// Make one when a profile opens, and call `stay` for as long as it shows.
@MainActor
@Observable
public final class PersonProfile {
    /// Nil until it was read. What was read before the profile opened shows at once.
    public private(set) var facts: FfiProfileItem?

    /// It could not be read, and is not being read either.
    public private(set) var hasFailed = false

    private let session: FfiSession
    private let userId: String

    @ObservationIgnored private var profiles: [FfiProfileItem] = []
    /// Whether the SDK has the profile and did not drop it since.
    @ObservationIgnored private var isHeld = false
    @ObservationIgnored private var reading: Task<Void, Never>?

    public init(session: FfiSession, userId: String) {
        self.session = session
        self.userId = userId
    }

    /// Keeps the profile up to date until the task is cancelled. Without a connection it is read
    /// once there is one.
    public func stay() async {
        while !Task.isCancelled, !session.isClosed() {
            try? await follow()
            try? await Task.sleep(for: .milliseconds(500))
        }
        reading?.cancel()
    }

    public func retry() {
        read()
    }

    private func follow() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.followProfiles() }
            group.addTask { try await self.followConnection() }
            for try await _ in group {}
        }
    }

    private func followProfiles() async throws {
        let subscription = session.observeProfiles()
        profiles = subscription.snapshot().items
        look()
        try await PapoModel.follow(subscription) { update in
            try self.profiles.apply(update.diffs.map(\.listEdit))
            self.look()
        }
    }

    private func look() {
        let held = profiles.first { $0.member.id == userId }
        if let held {
            facts = held
        } else if isHeld {
            read()
        }
        isHeld = held != nil
    }

    /// Reads it once for each connection: also a profile that is held, since nobody tells the SDK
    /// of a new banner or of what someone wrote about themselves.
    private func followConnection() async throws {
        var readDuring: UInt64?
        try await PapoModel.follow(session.observeConnection()) { status in
            guard status.state == .online, status.generation != readDuring else { return }
            readDuring = status.generation
            self.read()
        }
    }

    /// The profile itself arrives through the list.
    private func read() {
        reading?.cancel()
        hasFailed = false
        reading = Task {
            var isRead = false
            for _ in 1...Self.mostAttempts where !isRead {
                do {
                    _ = try await session.loadProfiles(userIds: [userId])
                    isRead = true
                } catch FfiError.Superseded {
                    // The person changed while they were read, or the connection did.
                } catch {
                    break
                }
                guard !Task.isCancelled else { return }
            }
            if !Task.isCancelled { hasFailed = !isRead }
        }
    }

    private static let mostAttempts = 3
}

extension FfiProfileSubscription: SdkSubscription {}

extension FfiProfileDiff {
    fileprivate var listEdit: SdkListEdit<FfiProfileItem> {
        switch self {
        case .append(let values): .append(values)
        case .clear: .clear
        case .pushFront(let value): .pushFront(value)
        case .pushBack(let value): .pushBack(value)
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let value): .insert(index, value)
        case .set(let index, let value): .set(index, value)
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let values): .reset(values)
        }
    }
}
