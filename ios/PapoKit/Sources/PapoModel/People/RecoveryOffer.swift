//! A link that sets a new password for somebody else, which the owner of a server makes when that
//! person cannot sign in any more. The server ends the link that it made for them before.

public import Foundation
public import Observation
public import PapoFFI

/// Make one with a profile, and `follow` for as long as it shows. The link goes with it.
@MainActor
@Observable
public final class RecoveryOffer {
    /// Whoever has it can take the account over, so nothing that prints this shows it.
    public struct Link: Sendable {
        fileprivate let made: FfiPasswordResetLink

        public var address: String { String(decoding: made.exposeUrl(), as: UTF8.self) }

        /// When it stops working. It works once. Nil when nobody can read what the server says.
        public var end: Date? { Date(served: made.expiresAt()) }
    }

    public enum Problem: Equatable, Sendable {
        case tooManyAttempts
        /// A link may have been made. Another try ends it.
        case noAnswer
        case failed
    }

    /// Whether the account may make one, by what the server said last.
    public private(set) var isAllowed = false
    public private(set) var isBusy = false
    public private(set) var problem: Problem?
    public private(set) var link: Link?

    @ObservationIgnored private let session: FfiSession
    @ObservationIgnored private let userId: String

    public init(session: FfiSession, userId: String) {
        self.session = session
        self.userId = userId
    }

    /// Follows what the account may do until its session ends or the task is cancelled.
    public func follow() async throws {
        let access = session.observeAccountCapabilities()
        update(access.snapshot().server)
        try await PapoModel.follow(access) { self.update($0.server) }
    }

    /// Has the server make a link. Does nothing while one is being made.
    public func make() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        problem = nil
        do {
            let answer = try await session.operations().preparePasswordReset(targetId: userId)
            if case .passwordReset(.link(let made)) = answer.value {
                link = Link(made: made)
            } else {
                problem = .failed
            }
        } catch {
            problem = Problem(error)
        }
    }

    private func update(_ state: FfiServerCapabilitiesState) {
        if case .available(let value) = state {
            isAllowed = value.resetOtherPassword
        } else {
            isAllowed = false
        }
    }
}

extension RecoveryOffer.Problem {
    init(_ error: any Error) {
        self =
            switch error {
            case FfiOperationError.Session(.Request(.problem(status: 429, _))),
                FfiOperationError.Session(.Request(.http(status: 429))):
                .tooManyAttempts
            case FfiOperationError.Unknown, FfiOperationError.Session(.Request(.notDispatched)),
                FfiOperationError.Session(.Timeout):
                .noAnswer
            default: .failed
            }
    }
}
