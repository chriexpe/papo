//! A new password for somebody who cannot sign in, with a link from the owner of their server. The
//! person says which server it is for. Link and password pass through here and are never kept.

public import Observation
public import PapoFFI

/// Make one when the form opens, and drop it with the form.
@MainActor
@Observable
public final class Recovery {
    public enum Place: Hashable, Sendable {
        /// A server that is saved here, by its ID.
        case saved(String)
        /// The one at `address`.
        case other
    }

    public enum Field: Hashable, Sendable {
        case link, place, address, password
    }

    public enum Problem: Equatable, Sendable {
        /// Not a link that sets a password, or one that is over or was used.
        case invalidLink
        /// The person has yet to say which server the link is for.
        case noPlace
        /// The link says that it is for another server.
        case otherServer
        case address(AddingServer.Line)
        /// The server asks for a longer one than Papo's rule does.
        case passwordRefused
        case tooManyAttempts
        /// Nothing was sent.
        case noAnswer
        /// The server was asked and did not say whether it took the password.
        case unclear
        case failed
    }

    /// The link as it was typed, pasted or opened.
    public var link = "" { didSet { if link != oldValue { problem = nil } } }
    /// Nil until the person says it.
    public var place: Place? { didSet { if place != oldValue { problem = nil } } }
    /// Of a server that is not saved here.
    public var address = "" { didSet { if address != oldValue { problem = nil } } }
    public var password = "" {
        didSet {
            guard password != oldValue else { return }
            problem = nil
            let taken = password.limited(to: .password)
            if taken != password { password = taken }
        }
    }
    public private(set) var isBusy = false
    /// What stopped the last attempt, until something is changed.
    public private(set) var problem: Problem?

    @ObservationIgnored private let client: FfiClient

    /// `server` is the ID of the one that the person is signing in to, if they came from there.
    public init(client: FfiClient, link: String = "", server: String? = nil) {
        self.client = client
        self.link = link
        place = server.map(Place.saved)
    }

    /// Whether the password would do.
    public var meetsRule: Bool { newPasswordRulesMet(password: password) }

    /// The first field that does not hold enough yet; nil when all can be sent.
    public var incomplete: Field? {
        if link.allSatisfy(\.isWhitespace) { return .link }
        switch place {
        case nil: return .place
        case .other where TypedAddress(address).isEmpty: return .address
        case .other, .saved: return meetsRule ? nil : .password
        }
    }

    /// Whether something was typed as the link that is none.
    public var isLinkInvalid: Bool { incomplete != .link && RecoveryLink(link) == nil }

    /// Whether what is sent to the typed address can be read on the way. It may be used all the same.
    public var isUnencrypted: Bool { place == .other && TypedAddress(address).isUnencrypted }

    /// Sets the password, once, and gives the ID of the server that took it. Nil when it was not set,
    /// or nobody can tell: `problem` says why.
    ///
    /// The server ends every session of the account. One that was not saved here is afterwards, also
    /// when it does not take the link: the person named it.
    public func save(saved: [FfiSavedServer]) async -> String? {
        guard !isBusy else { return nil }
        guard incomplete == nil else {
            if incomplete == .place { problem = .noPlace }
            return nil
        }
        problem = nil
        guard let link = RecoveryLink(link) else {
            problem = .invalidLink
            return nil
        }
        isBusy = true
        defer { isBusy = false }
        // What is typed from here on is not what is sent.
        let password = password
        do throws(Problem) {
            let server = try await server(for: link, saved: saved)
            try await use(link, on: server, password: password)
            return server.id
        } catch {
            problem = error
            return nil
        }
    }

    private struct Server {
        let id: String
        let address: String
    }

    /// The server that the person named, saved here by now.
    private func server(
        for link: RecoveryLink, saved: [FfiSavedServer]
    ) async throws(Problem) -> Server {
        if case .saved(let id) = place {
            if let named = link.server, named.id != id { throw .otherServer }
            return Server(id: id, address: saved.first { $0.id == id }?.address ?? "")
        }
        let typed = TypedAddress(address)
        guard let server = typed.server else {
            throw .address(.address(typed.problem ?? .malformed))
        }
        if let named = link.server, named.id != server.id { throw .otherServer }
        do {
            let id = try await client.addServer(typed: address, saved: saved)
            place = .saved(id)
            return Server(id: id, address: server.canonical)
        } catch {
            throw .address(AddingServer.Line(error, from: server))
        }
    }

    private func use(
        _ link: RecoveryLink, on server: Server, password: String
    ) async throws(Problem) {
        do {
            try await client.auth(serverId: server.id)
                .passwordReset(token: link.token, password: password)
        } catch {
            let problem = Problem(error)
            // iOS may be keeping the app from it, and does not say so.
            let isNear = ServerHost(address: server.address).isOnLocalNetwork
            throw problem == .noAnswer && isNear ? .address(.localNetwork) : problem
        }
    }
}

extension Recovery.Problem: Error {
    init(_ error: any Error) {
        guard case FfiAuthError.Failed(let kind, let reason) = error else {
            self = .failed
            return
        }
        self =
            switch (kind, reason) {
            case (.rateLimited, _): .tooManyAttempts
            case (_, .Request(.problem(_, .resetLinkInvalid))): .invalidLink
            case (_, .Request(.problem(_, .invalidParam))): .passwordRefused
            case (.noResponse, .Request(.notDispatched)): .noAnswer
            case (.noResponse, _): .unclear
            default: .failed
            }
    }
}
