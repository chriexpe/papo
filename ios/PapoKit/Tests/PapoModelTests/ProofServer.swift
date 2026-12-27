//! The real SDK against its own loopback server, for tests. Nothing here reaches a network.

import Foundation
import PapoFFI

@testable import PapoModel

/// Keeps test credentials in memory. An actor finishes one call before the next, so every read is
/// settled.
actor MemorySecretStore: FfiSecretStore {
    private var secrets: [FfiSecretKey: SecretBytes] = [:]

    func read(key: FfiSecretKey) async throws -> FfiSecretRead {
        FfiSecretRead(value: secrets[key], settled: true)
    }

    func write(key: FfiSecretKey, value: SecretBytes) async throws {
        secrets[key] = value
    }

    func delete(key: FfiSecretKey) async throws {
        secrets[key] = nil
    }

    /// As after the system lost or withheld the app's keychain.
    func loseEverything() {
        secrets = [:]
    }
}

typealias OpenProof =
    @Sendable (String, FfiProofConfig, any FfiSecretStore) throws -> FfiProductionProof

/// Starts a fresh server with a little seeded history, runs `body`, and shuts it all down. The SDK
/// keeps its files in `directory`, which is gone afterwards.
@MainActor
func withProof(
    messages: UInt32 = 80,
    members: UInt32 = 8,
    secrets: any FfiSecretStore = MemorySecretStore(),
    directory: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("papo-kit-\(UUID().uuidString)"),
    open: @escaping OpenProof = FfiProductionProof.open(directory:config:store:),
    body: @MainActor (FfiProductionProof) async throws -> Void
) async throws {
    // The server runs in this process and goes on writing to a connection that was dropped, as a
    // download is. On Linux that ends a program that does not ignore the signal, as Rust's own do.
    signal(SIGPIPE, SIG_IGN)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let config = FfiProofConfig(messagesPerChannel: messages, members: members, channels: 3)
    let proof = try await runBlocking {
        try open(directory.path, config, secrets)
    }
    let outcome: Swift.Result<Void, any Error>
    do {
        outcome = .success(try await body(proof))
    } catch {
        outcome = .failure(error)
    }
    try await runBlocking { try proof.shutdown() }
    try outcome.get()
}

/// As `withProof`, with its account signed in and online.
@MainActor
func withProofServer(
    messages: UInt32 = 80,
    members: UInt32 = 8,
    body: @MainActor (FfiProductionProof, FfiSession) async throws -> Void
) async throws {
    try await withProof(messages: messages, members: members) { proof in
        let session = try await proof.login(server: .primary)
        try await session.online()
        try await body(proof, session)
    }
}

/// Lends the proof's account to `body` as the app has it, signed in, online and followed.
@MainActor
func withOpenAccount(
    of proof: FfiProductionProof, body: @MainActor (OpenAccount) async throws -> Void
) async throws {
    let session = try await proof.login(server: .primary)
    try await session.online()
    let account = OpenAccount(session)
    let following = Task { await account.follow() }
    let outcome: Swift.Result<Void, any Error>
    do {
        outcome = .success(try await body(account))
    } catch {
        outcome = .failure(error)
    }
    following.cancel()
    await following.value
    try outcome.get()
}

extension FfiProductionProof {
    /// Opens the profile again after its client was shut down. The last call's end still holds it
    /// for a moment.
    @MainActor
    func reopened() async throws -> FfiClient {
        let deadline = ContinuousClock.now + .seconds(10)
        while true {
            do {
                return try await runBlocking { try self.reopenClient() }
            } catch FfiError.ProfileInUse where ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
        }
    }
}

extension FfiProofHold {
    /// Waits until the server holds the request, and fails instead of hanging when none comes:
    /// the time limit of a test does not end the generated wait.
    @MainActor
    func started(within limit: Duration = .seconds(10), line: Int = #line) async throws {
        let givingUp = Task {
            try await Task.sleep(for: limit)
            release()
        }
        defer { givingUp.cancel() }
        do {
            try await waitStarted()
        } catch FfiError.Cancelled {
            throw NeverHappened(line: line)
        }
    }
}

extension FfiSession {
    /// Waits until the account is online, and fails instead of hanging when it never is.
    @MainActor
    func online(line: Int = #line) async throws {
        var status: FfiConnectionStatus?
        let following = Task { try await follow(observeConnection()) { status = $0 } }
        defer { following.cancel() }
        try await eventually(line: line) {
            status?.state == .online && status?.generation == generation()
        }
    }

    /// Lends one raw SDK window to `body`, for what a whole conversation would hide.
    @MainActor
    func withTimeline(
        channelId: String, body: @MainActor (FfiTimeline) async throws -> Void
    ) async throws {
        try await withReleased(
            open: { try await openTimeline(channelId: channelId, opening: .live, config: .test) },
            release: { $0.release() },
            body: body)
    }
}

extension OpenAccounts {
    /// For tests in which nobody changed a setting.
    convenience init() { self.init(settings: DeviceSettings()) }
}

extension FfiTimelineConfig {
    /// Small pages and no dependence on the machine's time zone.
    static let test = FfiTimelineConfig(
        pageSize: 20, subscriberCapacity: 8, timeZone: .fixed(secondsEast: 0))
}

/// Waits for main-actor state to reach a condition, and fails instead of hanging when it doesn't.
@MainActor
func eventually(
    within limit: Duration = .seconds(10),
    line: Int = #line,
    _ condition: @MainActor () async throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + limit
    while try await !condition() {
        guard ContinuousClock.now < deadline else { throw NeverHappened(line: line) }
        try await Task.sleep(for: .milliseconds(5))
    }
}

struct NeverHappened: Error {
    /// Where it was waited for.
    let line: Int
}
