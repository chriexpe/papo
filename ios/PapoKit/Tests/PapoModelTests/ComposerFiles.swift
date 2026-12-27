//! A field with files in it, for tests.

import Foundation
import PapoFFI
import Testing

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

    /// `png` with a comment in it.
    static let commentedPng = Data(
        base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC3RFWHRDb21tZW50AFJ1YYNP5W0AAAANSURBVHjaY2T4z1APAAOGAYBaNH1rAAAAAElFTkSuQmCC"
    )!

    /// How a photo in the iPhone's own format begins.
    static let heicHead =
        Data([0, 0, 0, 24]) + Data("ftypheic".utf8) + Data([0, 0, 0, 0]) + Data("mif1heic".utf8)
}

/// Runs `body` with the field of the first channel, and stores its draft in the end.
@MainActor
func withComposer(
    settings: DeviceSettings = DeviceSettings(),
    body: @MainActor (FfiProductionProof, FfiSession, Composer) async throws -> Void
) async throws {
    try await withProofServer { proof, session in
        let composer = try proof.composer(session, settings: settings)
        await composer.load()
        try await body(proof, session, composer)
        await composer.saveNow()
    }
}

extension FfiProductionProof {
    /// Another field of the first channel. It did not read the stored draft yet, and stores only
    /// when told to.
    @MainActor
    func composer(
        _ session: FfiSession, settings: DeviceSettings = DeviceSettings(),
        attendance: AppAttendance = AppAttendance()
    ) throws -> Composer {
        try Composer(
            session: session, channelId: channelIds(server: .primary)[0], settings: settings,
            attendance: attendance, saveDelay: .seconds(600))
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

    /// Attaches one file and waits until the SDK has it.
    func attached(_ name: String, _ bytes: Data) async throws -> DraftAttachment {
        attach(name: name) { PickedFile(name: name, bytes: bytes) }
        try await eventually { self.hasItsFiles }
        return try #require(draft.attachments.last)
    }

    /// The files of the message that is sent now, as the server has them. `meanwhile` runs once it is
    /// on its way.
    func sentFiles(
        in session: FfiSession, meanwhile: () async -> Void = {}
    ) async throws -> [FfiAttachment] {
        var files: [FfiAttachment] = []
        try await session.withTimeline(channelId: channelId) { timeline in
            let state = TimelineState()
            let following = Task { try await state.follow(timeline, of: session) }
            try await eventually { !state.messageIds.isEmpty }
            send()
            await meanwhile()
            try await eventually {
                let row = state.image?.rows.last { $0.message?.isOwn == true }?.message
                files = row?.attachments ?? []
                return !files.isEmpty
            }
            following.cancel()
            try await following.value
        }
        return files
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
