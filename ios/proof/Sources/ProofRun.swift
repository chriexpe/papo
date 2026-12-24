//! Runs the proof's steps in order and stops at the first that fails: this image's media plugins
//! and call engine, then the real SDK client against an in-process loopback server with synthetic
//! data. It owns no UI.

import Foundation
import PapoNative

/// A step's own reason to fail, beside the errors the SDK throws.
struct ProofFailure: Error, CustomStringConvertible {
    let description: String
}

struct ProofRun: Sendable {
    private static let fixture = FfiProofConfig(messagesPerChannel: 200, members: 20, channels: 12)
    private static let pageSize: UInt8 = 50

    /// Called as each step ends.
    let onStep: @Sendable (ProofStep) async -> Void

    func run() async -> ProofReport {
        var steps: [ProofStep] = []

        /// Runs `work`, records what it returns or throws, and gives back its value on success.
        func step<Value>(
            _ name: String, _ work: () async throws -> (Value, String)
        ) async -> Value? {
            let ended: ProofStep
            var value: Value?
            do {
                let (result, detail) = try await work()
                value = result
                ended = ProofStep(name: name, passed: true, detail: detail)
            } catch {
                ended = ProofStep(name: name, passed: false, detail: String(describing: error))
            }
            steps.append(ended)
            await onStep(ended)
            return value
        }

        func finished(_ passed: Bool) -> ProofReport {
            ProofReport(passed: passed, steps: steps)
        }

        guard await step("GStreamer plugins", registerPlugins) != nil,
            await step("Call engine", runSyntheticCall) != nil,
            await step("SDK with native media", openNativeClient) != nil,
            let proof = await step("Test server", openFixture),
            let session = await step("Sign in", { try await signIn(proof) }),
            await step("Channels", { try await readChannels(proof, session) }) != nil,
            await step("Message history", { try await readHistory(proof, session) }) != nil,
            await step("Shut down", { try await shutDown(proof) }) != nil
        else { return finished(false) }
        return finished(true)
    }

    private func registerPlugins() async throws -> (Void, String) {
        guard try await offMain({ papo_ios_initialize() }) else {
            throw ProofFailure(description: "an element is missing")
        }
        return ((), "registered, none that calls need is missing")
    }

    private func runSyntheticCall() async throws -> (Void, String) {
        let failure = try await offMain { papo_ios_call_proof() }
        guard failure == 0 else {
            throw ProofFailure(description: "stopped at stage \(failure)")
        }
        return ((), "microphone line, offer, local network address, release")
    }

    /// Opens the production client with this image's media engine, on a profile of its own.
    private func openNativeClient() async throws -> (Void, String) {
        let root = try Self.freshDirectory("native")
        let support = try await offMain {
            let handle = papo_ios_native_services()
            guard handle != 0 else { throw ProofFailure(description: "no native services") }
            let client = try FfiClient.openWithNative(
                config: ffiClientConfig(dataRoot: root.path),
                store: MemorySecretStore(),
                services: try FfiConverterTypeFfiNativeServices_lift(handle))
            let support = client.audioSupport()
            _ = try client.shutdown()
            return support
        }
        guard support.processing else {
            throw ProofFailure(description: "no echo cancellation")
        }
        return ((), "echo cancellation available")
    }

    private func openFixture() async throws -> (FfiProductionProof, String) {
        let directory = try Self.freshDirectory("fixture")
        let proof = try await offMain {
            try FfiProductionProof.open(
                directory: directory.path, config: Self.fixture, store: MemorySecretStore())
        }
        return (proof, "running inside the app")
    }

    private func signIn(_ proof: FfiProductionProof) async throws -> (FfiSession, String) {
        let session = try await proof.login(server: .primary)
        try await proof.waitOnline(session: session)
        return (session, "online")
    }

    private func readChannels(
        _ proof: FfiProductionProof, _ session: FfiSession
    ) async throws -> (Void, String) {
        let expected = Set(proof.channelIds(server: .primary))
        let observer = session.observeChannels()
        defer { observer.cancel() }
        while true {
            // A new observation carries the whole list, so no edits need applying here.
            let current = session.observeChannels()
            defer { current.cancel() }
            let listed = Set(current.snapshot().items.map(\.id))
            if expected.isSubset(of: listed) {
                return ((), "\(expected.count) text channels")
            }
            guard try await observer.next() != nil else {
                throw ProofFailure(description: "the list closed")
            }
        }
    }

    private func readHistory(
        _ proof: FfiProductionProof, _ session: FfiSession
    ) async throws -> (Void, String) {
        guard let channel = proof.channelIds(server: .primary).first else {
            throw ProofFailure(description: "no channel")
        }
        let timeline = try await session.openTimeline(
            channelId: channel, opening: .live,
            config: FfiTimelineConfig(
                pageSize: Self.pageSize, subscriberCapacity: 8, timeZone: .fixed(secondsEast: 0)))
        defer { timeline.release() }
        _ = try await timeline.paginate(direction: .older)
        let observer = try timeline.subscribe()
        defer { observer.cancel() }
        let shown = observer.snapshot().items.compactMap { item in
            if case .message(let id, _, _, _, _) = item { id } else { nil }
        }
        let seeded = try proof.messageIds(server: .primary, channel: 0)
        // More than one page, so the older one arrived too.
        guard shown.count > Int(Self.pageSize), shown == seeded.suffix(shown.count) else {
            throw ProofFailure(description: "\(shown.count) messages, not the newest in order")
        }
        return ((), "the newest \(shown.count) messages, in order")
    }

    private func shutDown(_ proof: FfiProductionProof) async throws -> (Void, String) {
        try await offMain { try proof.shutdown() }
        return ((), "client and server released")
    }

    private static func freshDirectory(_ name: String) throws -> URL {
        let caches = try FileManager.default.url(
            for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = caches.appendingPathComponent("\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

/// Runs blocking `work` on a thread that is neither the main one nor one of Swift concurrency's.
private func offMain<Value: Sendable>(
    _ work: @escaping @Sendable () throws -> Value
) async throws -> Value {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async { continuation.resume(with: Result { try work() }) }
    }
}
