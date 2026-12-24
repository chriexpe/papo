//! The real SDK against its own loopback server, for tests. Nothing here reaches a network.

import Foundation
import PapoFFI

/// Keeps test credentials in memory. An actor finishes one call before the next, so every read is
/// settled.
private actor MemorySecretStore: FfiSecretStore {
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
}

/// Runs a call that blocks its thread where Swift's shared threads don't have to wait for it.
private func offSharedThreads<Value: Sendable>(
    _ work: @escaping @Sendable () throws -> Value
) async throws -> Value {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async {
            continuation.resume(with: Swift.Result { try work() })
        }
    }
}

/// Signs in on a fresh server with a little seeded history, runs `body`, and shuts it all down.
@MainActor
func withProofServer(
    messages: UInt32 = 80,
    body: @MainActor (FfiProductionProof, FfiSession) async throws -> Void
) async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("papo-kit-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let config = FfiProofConfig(messagesPerChannel: messages, members: 8, channels: 3)
    let proof = try await offSharedThreads {
        try FfiProductionProof.open(
            directory: directory.path, config: config, store: MemorySecretStore())
    }
    let outcome: Swift.Result<Void, any Error>
    do {
        let session = try await proof.login(server: .primary)
        try await proof.waitOnline(session: session)
        outcome = .success(try await body(proof, session))
    } catch {
        outcome = .failure(error)
    }
    try await offSharedThreads { try proof.shutdown() }
    try outcome.get()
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
    _ condition: @MainActor () throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + limit
    while try !condition() {
        guard ContinuousClock.now < deadline else { throw NeverHappened() }
        try await Task.sleep(for: .milliseconds(5))
    }
}

struct NeverHappened: Error {}
