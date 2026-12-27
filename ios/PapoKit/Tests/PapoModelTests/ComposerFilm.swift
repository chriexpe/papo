//! A field with a film in it, on a device that changes films as a test tells it to.

import Foundation
import PapoFFI

@testable import PapoModel

extension Data {
    /// A film of one byte more than can be sent.
    static var oversizedVideo: Data { video(ofBytes: Int(attachmentLimitBytes()) + 1) }

    /// Most of it is free space at its end, whose length stands before it.
    static func video(ofBytes size: Int) -> Data {
        let film = proofVideo()
        let space = UInt32(size - film.count)
        var bytes =
            film + Swift.withUnsafeBytes(of: space.bigEndian) { Data($0) } + Data("free".utf8)
        bytes.count = film.count + Int(space)
        return bytes
    }
}

/// Runs `body` with a film of fifteen seconds in the message's field, with a keyframe every five. A try
/// to change it gives `proofSmallVideo`, as often as `written` says, and fails then.
@MainActor
func withFilm(
    copyable: Bool = true, encodes: Bool = false, dataTracks: UInt16 = 0,
    written: UInt32 = 0,
    settings: DeviceSettings = DeviceSettings(), attendance: AppAttendance = AppAttendance(),
    _ body: @MainActor (FfiProductionProof, Composer, DraftAttachment) async throws -> Void
) async throws {
    let open: OpenProof = { directory, config, store in
        try .openWithVideoFacts(
            directory: directory, config: config, store: store, copyable: copyable,
            encodes: encodes, dataTracks: dataTracks, written: written)
    }
    try await withProof(open: open) { proof in
        let session = try await proof.login(server: .primary)
        try await session.online()
        let composer = try proof.composer(session, settings: settings, attendance: attendance)
        await composer.load()
        let film = try await composer.attached("trip.mp4", proofVideo())
        try await body(proof, composer, film)
    }
}
