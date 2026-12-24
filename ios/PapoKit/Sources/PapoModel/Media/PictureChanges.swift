//! Which pictures of an account changed on the server while they may be on screen, such as a new
//! profile picture. Loading them again is the app's.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class PictureChanges {
    private var revisions: [FfiMediaSource: Int] = [:]
    /// Goes up when every picture may have changed.
    private var resets = 0

    public init() {}

    /// Another number each time the picture may have changed.
    public func revision(of source: FfiMediaSource) -> Int {
        resets + revisions[source, default: 0]
    }

    /// Follows the session until it ends or the task is cancelled.
    public func follow(_ session: FfiSession) async throws {
        try await PapoModel.follow(try session.subscribeMediaChanges()) { change in
            switch change {
            case .source(let source): self.revisions[source, default: 0] += 1
            case .reset: self.resets += 1
            }
        }
    }
}
