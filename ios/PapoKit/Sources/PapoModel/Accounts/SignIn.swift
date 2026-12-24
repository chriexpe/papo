//! Signing in on one saved server: what it asks for next, and what went wrong. The SDK keeps the
//! accounts, their tokens and their state; passwords pass through here and are never kept.

public import Observation
public import PapoFFI

/// Signing in on one server, or signing in again as one of its accounts. Make another one when
/// the server shows another account.
@MainActor
@Observable
public final class SignIn {
    public enum Step: Equatable, Sendable {
        /// The account is being restored, or the server was not heard from yet: it says whether it
        /// is private.
        case connecting
        /// The password that everyone on a private server shares.
        case serverPassword
        case credentials
        /// The account can show its conversations, if need be from what is saved here.
        case done
    }

    /// Why someone who was in has to come here again.
    public enum Notice: Equatable, Sendable {
        /// The server no longer takes the sign-in of the account that is saved here.
        case sessionExpired
        /// What the server's password opened has closed again, which it does after a while.
        case accessExpired
    }

    public enum Problem: Equatable, Sendable {
        case wrongServerPassword
        case wrongCredentials
        case banned
        case usernameTaken
        case tooManyAttempts
        case noAnswer
        /// The device's keychain did not take or give the password.
        case keychain
        case failed
    }

    public let server: FfiSavedServer
    /// The account that signs in again; nil for one that is not saved here.
    public let account: FfiAccountId?
    /// The server's name and picture, once it answered.
    public private(set) var identity: FfiServerDiscovery?
    public private(set) var isBusy = false
    /// What stopped the last attempt, until the next one.
    public private(set) var problem: Problem?
    /// Whether the last attempt to create an account did so and then did not sign it in. It
    /// exists: offer to sign in, since creating it again would only say that the name is taken.
    public private(set) var hasRegistered = false

    private(set) var state: FfiAuthState
    /// Whether the server said who it is, or gave no answer.
    private var hasAsked = false
    /// Whether the server took its shared password.
    private var isUnlocked = false
    /// Whether the server took it once and wants it again.
    private var hasLapsed = false
    /// Whether an attempt here has not ended signed in yet. After one that got no answer the SDK
    /// says `needsServer`, as it does of an account that is signed in and cannot reach its server.
    private var isAttempting = false

    @ObservationIgnored private let client: FfiClient
    @ObservationIgnored private var auth: FfiAuth
    @ObservationIgnored private var watching: FfiAuthSubscription?

    /// `account` is the one the server shows, if any. Throws when the server or account is gone.
    public init(client: FfiClient, server: FfiSavedServer, account: FfiAccountId?) throws {
        self.client = client
        self.server = server
        self.account = account
        // An account's own handle signs in that account only: anyone else is refused, not saved.
        auth =
            if let account {
                try client.accountAuth(account: account)
            } else {
                try client.auth(serverId: server.id)
            }
        state = auth.state()
    }

    public var step: Step {
        switch state {
        // Not before the attempt is over: the account must also be the one its server shows.
        case .ready where !isBusy, .needsServer where !isAttempting: .done
        case .restoring: .connecting
        case .signedOut where isUnheard, .expired where isUnheard: .connecting
        // Taking the password changes nothing in the state of an account that is saved here.
        case .needsServerPassword where !isUnlocked: .serverPassword
        case .signedOut where isLocked, .expired where isLocked, .needsServer where isLocked:
            .serverPassword
        case .ready, .needsServer, .needsServerPassword, .signedOut, .signingIn, .expired,
            .unsupported:
            .credentials
        }
    }

    /// What to call the server: its name, or its address until it says one.
    public var serverName: String {
        guard let name = identity?.name, !name.isEmpty else { return server.shortAddress }
        return name
    }

    public var notice: Notice? {
        switch step {
        case .serverPassword where hasLapsed: .accessExpired
        case .credentials where account != nil: .sessionExpired
        case .connecting, .serverPassword, .credentials, .done: nil
        }
    }

    private var isUnheard: Bool { !hasAsked && !isAttempting }
    private var isLocked: Bool { identity?.public == false && !isUnlocked }

    /// Follows the account's state until the client closes or the task is cancelled.
    public func follow() async throws {
        // On its own: a server that does not answer must not hold up the end of this.
        Task { await askIdentity() }
        var watched: FfiAuth
        repeat {
            watched = auth
            let subscription = watched.observe()
            watching = subscription
            state = watched.state()
            try await PapoModel.follow(subscription) { self.state = $0 }
        } while auth !== watched && !Task.isCancelled
    }

    /// Drops the problem of the last attempt, once what it was about was changed.
    public func forgetProblem() {
        problem = nil
    }

    /// Whether to offer another server in place of this one: it is the only one, and nobody was
    /// signed in on it yet. With more servers the list of them is the way.
    public func canChangeServer(_ accounts: Accounts) -> Bool {
        accounts.servers.count == 1 && accounts.activeAccount(of: server.id) == nil
    }

    /// Takes the server off this device again, as after a wrong address. It stays when an account
    /// is saved on it.
    public func removeServer() async {
        guard !isBusy else { return }
        problem = nil
        do {
            _ = try await client.removeServerIfEmpty(serverId: server.id)
        } catch {
            problem = .failed
        }
    }

    /// Gives a private server its shared password.
    public func unlock(serverPassword: String) async {
        await attempt(serverPassword: true) {
            try await auth.serverLogin(password: serverPassword)
            isUnlocked = true
        }
    }

    /// Signs in, and makes the account the one its server shows.
    public func signIn(username: String, password: String) async {
        await attempt { try await logIn(username, password) }
    }

    /// Creates an account and signs in with it.
    public func register(username: String, password: String) async {
        await attempt {
            hasRegistered = false
            _ = try await auth.register(username: username, password: password)
            hasRegistered = true
            try await logIn(username, password)
        }
    }

    private func logIn(_ username: String, _ password: String) async throws {
        let session = try await client.signIn(
            through: auth, username: username, password: password)
        // The handle that signed in does not follow the session it made.
        auth = try client.accountAuth(account: session.account())
        state = auth.state()
        isAttempting = false
        watching?.cancel()
    }

    private func attempt(serverPassword: Bool = false, _ action: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        isAttempting = true
        problem = nil
        do {
            try await action()
        } catch FfiAuthError.Failed(.serverAccessRequired, _) where !serverPassword {
            // Its password is the next step: it was not given yet, or the access it gave has
            // lapsed. What was typed now is not at fault.
            hasLapsed = isUnlocked
            isUnlocked = false
        } catch {
            problem = Problem(error, serverPassword: serverPassword)
        }
        isBusy = false
    }

    private func askIdentity() async {
        // Without an answer the address stands in for the name, or what the server said before.
        if let answer = try? await client.discover(address: server.address) { identity = answer }
        hasAsked = true
    }
}

extension FfiClient {
    /// Signs in, and makes the account the one its server shows.
    func signIn(
        through auth: FfiAuth, username: String, password: String
    ) async throws -> FfiSession {
        let session = try await auth.login(
            username: username, password: password, createdAtUs: .unixMicrosecondsNow)
        try await session.makeActive()
        return session
    }
}

extension SignIn.Problem {
    init(_ error: any Error, serverPassword: Bool = false) {
        guard case FfiAuthError.Failed(let kind, let reason) = error else {
            self = .failed
            return
        }
        switch kind {
        case .serverAccessRequired: self = .wrongServerPassword
        case .invalidCredentials: self = serverPassword ? .wrongServerPassword : .wrongCredentials
        case .banned: self = .banned
        case .usernameTaken: self = .usernameTaken
        case .rateLimited: self = .tooManyAttempts
        case .noResponse: self = .noAnswer
        case .unsupported, nil:
            switch reason {
            // Signing in again as someone else than the account.
            case .Client(.identity): self = .wrongCredentials
            case .Credential: self = .keychain
            default: self = .failed
            }
        }
    }
}
