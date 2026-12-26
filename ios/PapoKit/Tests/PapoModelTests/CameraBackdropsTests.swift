//! What stands behind the person in the camera's picture, with an SDK that is made up.

import Foundation
import PapoFFI
import Synchronization
import Testing

@testable import PapoModel

private final class MadeUpEffects: FfiCameraEffects, @unchecked Sendable {
    private let states = AsyncStream<FfiCameraEffectState>.makeStream()

    init() { super.init(noHandle: .init()) }
    required init(unsafeFromHandle handle: UInt64) { fatalError("made up") }

    func say(_ state: FfiCameraEffectState) { states.continuation.yield(state) }

    override func next() async throws -> FfiCameraEffectState? {
        for await state in states.stream { return state }
        return nil
    }
    override func cancel() { states.continuation.finish() }
}

/// Keeps what it is told, and says it as the SDK does.
private final class MadeUpKeeper: BackdropKeeper, Sendable {
    private struct Kept {
        var state = FfiCameraEffectState(
            background: .off, strength: 0, quality: .auto, status: .idle, lastBlur: nil, image: nil)
        var images = ["first"]
        var strengths: [UInt8] = []
        var isFull = false
        var fails = false
    }

    private let kept = Mutex(Kept())
    private let effects = MadeUpEffects()

    var strengths: [UInt8] { kept.withLock { $0.strengths } }
    func fill() { kept.withLock { $0.isFull = true } }
    func fail() { kept.withLock { $0.fails = true } }

    func cameraEffects() -> FfiCameraEffects? {
        effects.say(kept.withLock { $0.state })
        return effects
    }

    func setCameraBackground(mode: FfiCameraBackground, strength: UInt8, image: Data) async throws {
        try change {
            ($0.state.background, $0.state.strength, $0.state.image) = (mode, strength, nil)
            if mode == .blur {
                $0.state.lastBlur = strength
                $0.strengths.append(strength)
            }
        }
    }

    func setCameraEffectQuality(quality: FfiCameraEffectQuality) async throws {
        try change { $0.state.quality = quality }
    }

    func cameraThumbnail(
        background: FfiCameraBackground, image: String?
    ) async throws -> FfiCameraThumbnail? { .dot }

    func chooseCameraImage(id: String) async throws {
        try change { ($0.state.background, $0.state.image) = (.custom, id) }
    }

    func importCameraImage(bytes: Data) async throws -> FfiCameraImport {
        if bytes.isEmpty { return .unreadable }
        return kept.withLock { kept in
            guard !kept.isFull else { return .full }
            kept.images.append("new")
            return .saved(id: "new", thumbnail: .dot)
        }
    }

    func removeCameraImage(id: String) async throws {
        kept.withLock { kept in kept.images.removeAll { $0 == id } }
    }

    func savedCameraImages() async throws -> [String] { kept.withLock { $0.images } }

    private func change(_ body: (inout Kept) -> Void) throws {
        let state = try kept.withLock { kept in
            guard !kept.fails else { throw FfiError.Unavailable }
            body(&kept)
            return kept.state
        }
        effects.say(state)
    }
}

extension FfiCameraThumbnail {
    fileprivate static let dot = FfiCameraThumbnail(
        widthPx: 1, heightPx: 1, rgba: Data([0, 0, 0, 255]))
}

@MainActor
@Suite struct CameraBackdropsTests {
    private let keeper = MadeUpKeeper()

    private func following(_ body: (CameraBackdrops) async throws -> Void) async throws {
        let backdrops = CameraBackdrops(keeper: keeper)
        let following = Task { try await backdrops.follow() }
        defer { following.cancel() }
        try await eventually { backdrops.chosen != nil }
        try await body(backdrops)
    }

    @Test(.timeLimit(.minutes(1)))
    func theKeptChoiceAndTheOwnImagesShow() async throws {
        try await following { backdrops in
            #expect(backdrops.chosen == .off)
            #expect(backdrops.all == [.off, .blur, .hills, .dusk, .image("first")])
            try await eventually { backdrops.thumbnails.count == 3 }
            #expect(backdrops.thumbnails[.blur] == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatIsChosenIsWhatTheSdkKept() async throws {
        try await following { backdrops in
            await backdrops.choose(.hills)
            try await eventually { backdrops.chosen == .hills }
            await backdrops.choose(.image("first"))
            try await eventually { backdrops.chosen == .image("first") }
            keeper.fail()
            await backdrops.choose(.off)
            #expect(backdrops.problem == .notSaved)
            #expect(backdrops.chosen == .image("first"))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theBlurFollowsTheFingerAndEndsWhereItDid() async throws {
        try await following { backdrops in
            for percent: UInt8 in [10, 20, 30, 40] { backdrops.blur(by: percent) }
            #expect(backdrops.strength == 40)
            try await eventually { keeper.strengths.last == 40 && backdrops.chosen == .blur }
            #expect(keeper.strengths == [40], "those that the finger had left are not saved")
            // It is as strong as before when it is chosen again.
            await backdrops.choose(.dusk)
            await backdrops.choose(.blur)
            #expect(keeper.strengths == [40, 40])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func anAddedImageIsChosenAndARemovedOneGoes() async throws {
        try await following { backdrops in
            await backdrops.add(Data([1]))
            try await eventually { backdrops.chosen == .image("new") }
            #expect(backdrops.images == ["first", "new"] && backdrops.problem == nil)
            await backdrops.remove("first")
            #expect(backdrops.images == ["new"])
            await backdrops.add(Data())
            #expect(backdrops.problem == .unreadable)
            keeper.fill()
            await backdrops.add(Data([1]))
            #expect(backdrops.problem == .full && backdrops.images == ["new"])
        }
    }
}
