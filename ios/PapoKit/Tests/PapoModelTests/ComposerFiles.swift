//! A field with files in it, for tests.

import Foundation
import PapoFFI

@testable import PapoModel

/// Holds up whoever passes until a test opens it.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        for one in waiting { one.resume() }
        waiting = []
    }

    func pass() async {
        if isOpen { return }
        await withCheckedContinuation { waiting.append($0) }
    }
}

extension Data {
    /// The smallest whole PNG: one pixel.
    static let png = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
    )!
}

/// Runs `body` with the field of the first channel, and stores its draft in the end.
@MainActor
func withComposer(
    body: @MainActor (FfiProductionProof, FfiSession, Composer) async throws -> Void
) async throws {
    try await withProofServer { proof, session in
        let composer = try proof.composer(session)
        await composer.load()
        try await body(proof, session, composer)
        await composer.saveNow()
    }
}

extension FfiProductionProof {
    /// Another field of the first channel. It did not read the stored draft yet, and stores only
    /// when told to.
    @MainActor
    func composer(_ session: FfiSession) throws -> Composer {
        try Composer(
            session: session, channelId: channelIds(server: .primary)[0],
            saveDelay: .seconds(600))
    }
}

extension Composer {
    var fileNames: [String] { draft.attachments.map(\.name) }

    /// Whether the SDK has every file.
    var hasItsFiles: Bool {
        draft.attachments.allSatisfy { if case .ready = $0.state { true } else { false } }
    }

    /// Attaches files with a few bytes, which are called "photo" until they are fetched.
    func attach(_ names: String..., behind gate: Gate? = nil) {
        for name in names {
            attach(name: "photo") {
                await gate?.pass()
                return PickedFile(name: name, bytes: Data("bytes of \(name)".utf8))
            }
        }
    }

    /// Attaches a file of this size that takes no room on the disk.
    func attach(megabytes: UInt64) {
        attach(name: "film") {
            let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try Data().write(to: url)
            let file = try FileHandle(forWritingTo: url)
            try file.truncate(atOffset: megabytes * 1024 * 1024)
            try file.close()
            return try PickedFile(name: "\(megabytes).mov", takingOver: url)
        }
    }
}

extension FfiSession {
    /// The files of the draft that is stored for the channel of `composer`.
    @MainActor
    func storedFileNames(_ composer: Composer) async throws -> [String] {
        try await outgoing().draft(channelId: composer.channelId)?.body.message.attachments
            .map(\.filename) ?? []
    }
}
