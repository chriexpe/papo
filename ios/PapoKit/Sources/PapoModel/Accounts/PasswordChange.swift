//! A new password for an account that is signed in. The server then ends every session of the account,
//! this one too, so the device signs in again unless the person wants it out with the others. The
//! password passes through here and is never kept.

public import Observation
public import PapoFFI

/// Make one when the form opens.
@MainActor
@Observable
public final class PasswordChange {
    public enum Field: Hashable, Sendable {
        case password, repeated
    }

    public enum Problem: Equatable, Sendable {
        /// The two entries are not the same.
        case different
        /// The server asks for a longer one than Papo's rule does.
        case refused
        case tooManyAttempts
        /// Nothing was changed.
        case noAnswer
        /// The server was asked and did not say whether it took the password.
        case unclear
        case failed
    }

    /// What became of this device once the password was changed.
    public enum Outcome: Equatable, Sendable {
        case signedIn
        /// The account is still saved here and has to sign in again.
        case signedOut
    }

    public var password = "" { didSet { entered(password, before: oldValue, in: \.password) } }
    public var repeated = "" { didSet { entered(repeated, before: oldValue, in: \.repeated) } }
    public var staysSignedIn = true
    public private(set) var isBusy = false
    public private(set) var problem: Problem?

    public let username: String

    @ObservationIgnored private let session: FfiSession
    @ObservationIgnored private let auth: FfiAuth

    public init(session: FfiSession, username: String) {
        self.session = session
        self.username = username
        auth = session.auth()
    }

    /// Whether the password would do.
    public var meetsRule: Bool { newPasswordRulesMet(password: password) }

    /// The first field that does not hold enough yet; nil when both can be compared and sent.
    public var incomplete: Field? {
        if !meetsRule { return .password }
        return repeated.isEmpty ? .repeated : nil
    }

    /// Sends the password, once. Nil when it was not changed, or nobody can tell: `problem` says why.
    ///
    /// Goes on to the end when its task is cancelled. Between the two halves nobody is signed in.
    public func save() async -> Outcome? {
        guard !isBusy, incomplete == nil else { return nil }
        guard password == repeated else {
            problem = .different
            return nil
        }
        isBusy = true
        defer { isBusy = false }
        problem = nil
        // What is typed from here on is not what was sent.
        let password = password
        do {
            _ = try await session.operations().changePassword(password: password)
        } catch {
            problem = Problem(error)
            return nil
        }
        if staysSignedIn, await signInAgain(password) { return .signedIn }
        // Has the SDK find out now that the session is over, and not with the next thing it is for.
        try? await auth.refresh()
        return .signedOut
    }

    /// The account's own handle lets in nobody else, and nobody at all once the account left the app.
    private func signInAgain(_ password: String) async -> Bool {
        let again = try? await auth.login(
            username: username, password: password, createdAtUs: .unixMicrosecondsNow)
        return again != nil
    }

    private func entered(
        _ text: String, before: String, in field: ReferenceWritableKeyPath<PasswordChange, String>
    ) {
        guard text != before else { return }
        problem = nil
        let taken = text.limited(to: .password)
        if taken != text { self[keyPath: field] = taken }
    }
}

extension PasswordChange.Problem {
    init(_ error: any Error) {
        self =
            switch error {
            case FfiOperationError.Unknown: .unclear
            case FfiOperationError.Session(.Request(.problem(_, .invalidParam))): .refused
            case FfiOperationError.Session(.Request(.problem(status: 429, _))),
                FfiOperationError.Session(.Request(.http(status: 429))):
                .tooManyAttempts
            case FfiOperationError.Session(.Request(.notDispatched)),
                FfiOperationError.Session(.Timeout):
                .noAnswer
            default: .failed
            }
    }
}
