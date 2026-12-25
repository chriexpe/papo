//! Adding a server: the address a person types, what to say about it, and the setup that a new
//! server needs first. The SDK asks the server and saves it.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class AddingServer {
    /// The one thing to say about the address.
    public enum Line: Equatable, Sendable {
        case address(TypedAddress.Problem)
        /// Anyone on the way can read along. The address may be used all the same.
        case unencrypted
        case alreadyAdded(FfiSavedServer)
        /// No answer from the network this device is in, which iOS may be keeping from the app.
        case localNetwork
        case failed(AddServerProblem)
    }

    public var typed = "" {
        didSet {
            guard typed != oldValue else { return }
            address = TypedAddress(typed)
            isSubmitted = false
            answer = nil
        }
    }

    public private(set) var isBusy = false
    /// The setup of the server at the address, once it turned out to need one.
    public private(set) var setup: ServerSetup?

    private var address = TypedAddress("")
    /// Whether the address was sent off since it was last edited.
    private var isSubmitted = false
    /// What came of that.
    private var answer: Line?

    @ObservationIgnored private let client: FfiClient

    public init(client: FfiClient) {
        self.client = client
    }

    /// Whether there is anything to send.
    public var isEmpty: Bool { address.isEmpty }

    /// Nothing about an address that is still being typed.
    public func line(isEditing: Bool) -> Line? {
        if let answer { return answer }
        guard isSubmitted || !isEditing else { return nil }
        if let problem = address.problem { return .address(problem) }
        return address.isUnencrypted ? .unencrypted : nil
    }

    /// Saves the server at the address and gives its ID. Gives nil when there is something to
    /// say first, or a server to set up.
    public func connect(saved: [FfiSavedServer]) async -> String? {
        guard !isBusy else { return nil }
        answer = nil
        isSubmitted = true
        guard let server = address.server else { return nil }
        if let known = saved.first(where: { $0.id == server.id }) {
            answer = .alreadyAdded(known)
            return nil
        }
        isBusy = true
        defer { isBusy = false }
        let asked = typed
        do {
            return try await client.addServer(typed: asked, saved: saved)
        } catch {
            // The answer is about the address that was asked, not about one typed since.
            if typed == asked { show(error, from: server) }
            return nil
        }
    }

    /// Gives up the setup and goes back to the address.
    public func changeServer() {
        setup = nil
    }

    private func show(_ problem: AddServerProblem, from server: FfiServerAddress) {
        if problem == .notSetUp {
            setup = ServerSetup(client: client, typed: server.canonical)
        } else {
            answer = Line(problem, from: server)
        }
    }
}

extension AddingServer.Line {
    /// What to say about the server at an address that could not be added.
    init(_ problem: AddServerProblem, from server: FfiServerAddress) {
        let isNear = ServerHost(address: server.canonical).isOnLocalNetwork
        self = problem == .unreachable && isNear ? .localNetwork : .failed(problem)
    }
}
