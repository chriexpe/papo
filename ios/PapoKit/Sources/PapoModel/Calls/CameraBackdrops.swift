//! What stands behind the person in their camera's picture. The SDK keeps the choice and the person's own
//! images on this iPhone; this shows both, and changes them one after another. The engine puts them
//! into the picture.

public import Foundation
public import Observation
public import PapoFFI

/// What of the SDK's client this needs.
protocol BackdropKeeper: Sendable {
    func cameraEffects() -> FfiCameraEffects?
    func setCameraBackground(mode: FfiCameraBackground, strength: UInt8, image: Data) async throws
    func setCameraEffectQuality(quality: FfiCameraEffectQuality) async throws
    func cameraThumbnail(background: FfiCameraBackground, image: String?) async throws
        -> FfiCameraThumbnail?
    func chooseCameraImage(id: String) async throws
    func importCameraImage(bytes: Data) async throws -> FfiCameraImport
    func removeCameraImage(id: String) async throws
    func savedCameraImages() async throws -> [String]
}

extension FfiClient: BackdropKeeper {}
extension FfiCameraEffects: SdkSubscription {}

@MainActor
@Observable
public final class CameraBackdrops {
    public enum Backdrop: Hashable, Sendable {
        case off, blur, hills, dusk
        /// One of the person's own, by the SDK's name for it.
        case image(String)
    }

    public enum Problem: Equatable, Sendable {
        case notSaved
        /// No picture that the engine reads, or too large a file.
        case unreadable
        /// One has to go before another can come.
        case full
    }

    /// Nil until the SDK said it, and for an own image that was removed since.
    public private(set) var chosen: Backdrop?
    /// The person's own, oldest first.
    public private(set) var images: [String] = []
    public private(set) var thumbnails: [Backdrop: FfiCameraThumbnail] = [:]
    /// In percent, also while something else than the blur is chosen.
    public private(set) var strength: UInt8 = 55
    public private(set) var quality = FfiCameraEffectQuality.auto
    /// Of the camera that is open now.
    public private(set) var status = FfiCameraEffectStatus.idle
    /// Of the last change, until the next one.
    public private(set) var problem: Problem?

    /// Whether the engine can change the camera's picture at all.
    public let isAvailable: Bool

    private let keeper: any BackdropKeeper
    /// The strength to set next. A finger on the slider asks for more of them than can be saved.
    @ObservationIgnored private var wantedStrength: UInt8?
    @ObservationIgnored private var isBlurring = false

    public convenience init(client: FfiClient) { self.init(keeper: client) }

    init(keeper: any BackdropKeeper) {
        self.keeper = keeper
        isAvailable = keeper.cameraEffects() != nil
    }

    /// All that can be chosen, in the order in which they show.
    public var all: [Backdrop] { [.off, .blur, .hills, .dusk] + images.map(Backdrop.image) }

    /// Keeps all of this right until the task is cancelled. Returns at once when it is not available.
    public func follow() async throws {
        guard let effects = keeper.cameraEffects() else { return }
        images = try await keeper.savedCameraImages()
        async let pictures: Void = loadThumbnails()
        try await PapoModel.follow(effects) { show($0) }
        await pictures
    }

    public func choose(_ backdrop: Backdrop) async {
        await change {
            switch backdrop {
            case .off: try await set(.off)
            case .blur: try await set(.blur, strength: strength)
            case .hills: try await set(.hills)
            case .dusk: try await set(.dusk)
            case .image(let id): try await keeper.chooseCameraImage(id: id)
            }
        }
    }

    /// Shows in the camera's picture while the finger still moves.
    public func blur(by percent: UInt8) {
        (strength, wantedStrength) = (percent, percent)
        guard !isBlurring else { return }
        isBlurring = true
        Task {
            while let percent = wantedStrength {
                wantedStrength = nil
                await change { try await set(.blur, strength: percent) }
            }
            isBlurring = false
        }
    }

    public func setQuality(_ quality: FfiCameraEffectQuality) async {
        await change { try await keeper.setCameraEffectQuality(quality: quality) }
    }

    /// Keeps the picture in a file among the person's own, and chooses it.
    public func add(_ file: Data) async {
        await change {
            switch try await keeper.importCameraImage(bytes: file) {
            case .saved(let id, let thumbnail):
                if !images.contains(id) { images.append(id) }
                thumbnails[.image(id)] = thumbnail
                try await keeper.chooseCameraImage(id: id)
            case .unreadable: problem = .unreadable
            case .full: problem = .full
            }
        }
    }

    /// For a picture that could not be had at all.
    public func couldNotRead() { problem = .unreadable }

    /// The camera keeps showing it when it is the chosen one, until another is chosen.
    public func remove(_ id: String) async {
        await change {
            try await keeper.removeCameraImage(id: id)
            images.removeAll { $0 == id }
            thumbnails[.image(id)] = nil
        }
    }

    private func set(_ background: FfiCameraBackground, strength: UInt8 = 0) async throws {
        try await keeper.setCameraBackground(mode: background, strength: strength, image: Data())
    }

    private func change(_ body: () async throws -> Void) async {
        problem = nil
        do { try await body() } catch { problem = .notSaved }
    }

    private func show(_ state: FfiCameraEffectState) {
        chosen =
            switch state.background {
            case .off: .off
            case .blur: .blur
            case .hills: .hills
            case .dusk: .dusk
            case .custom: state.image.map(Backdrop.image)
            }
        (quality, status) = (state.quality, state.status)
        // The finger is ahead of what was saved.
        if !isBlurring, let last = state.lastBlur { strength = last }
    }

    private func loadThumbnails() async {
        for backdrop in all where thumbnails[backdrop] == nil {
            let (background, image): (FfiCameraBackground, String?) =
                switch backdrop {
                case .off, .blur: (.off, nil)
                case .hills: (.hills, nil)
                case .dusk: (.dusk, nil)
                case .image(let id): (.custom, id)
                }
            guard background != .off else { continue }
            // One that cannot be read has only its name.
            let thumbnail = try? await keeper.cameraThumbnail(background: background, image: image)
            if let thumbnail { thumbnails[backdrop] = thumbnail }
        }
    }
}
