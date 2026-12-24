//! The first setup of a server that nobody has configured: its owner's account, then its name.
//! The SDK does the work; this holds the step, and the owner's password until the server exists.

public import Observation
public import PapoFFI

/// The setup of one server. Drop it to give up: nothing here is saved.
@MainActor
@Observable
public final class ServerSetup {
    public enum Step: Equatable, Sendable {
        case owner
        case name
        /// The server exists and is saved under this ID. Its owner is signed in, unless that last
        /// part failed: then the server asks for it like any other.
        case done(serverId: String)
    }

    public enum Problem: Equatable, Sendable {
        case owner(SignIn.Problem)
        case server(AddServerProblem)
        case failed
    }

    private struct Owner {
        let username: String
        let password: String
    }

    public let address: String
    public private(set) var step = Step.owner
    public private(set) var isBusy = false
    /// What stopped the last attempt, until the next one.
    public private(set) var problem: Problem?

    @ObservationIgnored private let client: FfiClient
    @ObservationIgnored private var owner: Owner?
    /// Good for one creation. A new one is asked for before the next try.
    @ObservationIgnored private var setup: FfiServerSetup?

    /// For the address that `addServer` found to be not set up.
    public init(client: FfiClient, typed: String) {
        self.client = client
        address = FfiClient.address(typed: typed)
    }

    /// Drops the problem of the last attempt, once what it was about was changed.
    public func forgetProblem() {
        problem = nil
    }

    /// Takes the owner's account, which `isNew` creates first.
    public func use(username: String, password: String, isNew: Bool) async {
        await attempt {
            if isNew {
                _ = try await openSetup().registerOwner(
                    username: username, password: SecretBytes(password.utf8))
            }
            owner = Owner(username: username, password: password)
            step = .name
        }
    }

    /// Creates the server: public, with no picture. The owner can change that in its settings.
    public func create(name: String) async {
        guard let owner else { return }
        await attempt {
            let outcome = try await openSetup().provision(
                username: owner.username, password: SecretBytes(owner.password.utf8),
                request: FfiCreateServerRequest(
                    name: name, iconBlob: nil, iconFormat: nil, password: nil, public: true))
            switch outcome.result {
            case .created, .alreadyConfigured:
                try await enter()
            case .authenticationFailed(let reason):
                self.owner = nil
                step = .owner
                problem = .owner(SignIn.Problem(reason))
            case .unknown:
                // It may exist by now. Asking the server settles it; creating again would guess.
                _ = try await openSetup()
                problem = .failed
            case .rejected, .notDispatched, .unsupported:
                problem = .failed
            }
        }
    }

    /// A setup that was not used yet. Throws `AlreadyConfigured` once the server exists.
    private func openSetup() async throws -> FfiServerSetup {
        if let setup, !setup.isConsumed() { return setup }
        let fresh = try await client.prepareServerSetup(address: address)
        setup = fresh
        return fresh
    }

    private func enter() async throws {
        let server = try await client.addServer(address: address, addedAtUs: .unixMicrosecondsNow)
        if let owner {
            // Whoever set the server up may be someone else. Then its sign-in says so.
            _ = try? await client.signIn(
                through: client.auth(serverId: server.id),
                username: owner.username, password: owner.password)
        }
        owner = nil
        step = .done(serverId: server.id)
    }

    private func attempt(_ action: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        problem = nil
        do {
            do {
                try await action()
            } catch FfiServerSetupError.AlreadyConfigured {
                try await enter()
            }
        } catch {
            problem = Problem(error)
        }
        isBusy = false
    }
}

extension ServerSetup.Problem {
    fileprivate init(_ error: any Error) {
        self =
            switch error {
            case FfiServerSetupError.Discovery(let reason): .server(AddServerProblem(reason))
            case FfiServerSetupError.RegistrationRejected(let reason):
                .owner(SignIn.Problem(reason))
            case is FfiDiscoveryError: .server(AddServerProblem(error))
            default: .failed
            }
    }
}
