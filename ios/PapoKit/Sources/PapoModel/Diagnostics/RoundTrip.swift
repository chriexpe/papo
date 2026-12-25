//! How long an account's server takes to answer, as the connection that is up measures it. Whether it
//! can be reached at all is `ServerFacts`'.

public import Observation
public import PapoFFI

/// The delay of one exact session. Another session gets a fresh one.
@MainActor
@Observable
public final class RoundTrip {
    /// Nil until the connection that is up was measured, which takes until its first heartbeat.
    public var milliseconds: Int? {
        guard let status, status.state == .online, let measured,
            measured.generation == status.generation
        else { return nil }
        return Int(clamping: measured.roundTripUs / 1000)
    }

    private var status: FfiConnectionStatus?
    /// Can be the one of an earlier connection.
    private var measured: FfiRoundTrip?

    public init() {}

    /// Follows the session until it ends or the task is cancelled.
    public func follow(_ session: FfiSession) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await PapoModel.follow(session.observeConnection()) { self.learn($0) }
            }
            group.addTask {
                try await PapoModel.follow(session.observeRoundTrip()) { self.learn($0) }
            }
            for try await _ in group {}
        }
    }

    func learn(_ status: FfiConnectionStatus) { self.status = status }

    func learn(_ state: FfiRoundTripState) {
        measured =
            switch state {
            case .unmeasured: nil
            case .measured(let value): value
            }
    }
}

extension FfiRoundTripSubscription: SdkSubscription {}
