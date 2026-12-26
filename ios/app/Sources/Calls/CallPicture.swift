//! What one person shows in a call, their camera or their screen, as a view that can move from place
//! to place: a tile, a card in the conversation, a floating window. The frames are `CallFrames`'s.

import AVFoundation
import PapoFFI
import PapoNative
import SwiftUI

/// Receives the picture from when it is made until `close`.
@Observable
final class CallPicture {
    /// Width by height of the picture that shows. Nil before the first one.
    private(set) var size: CGSize?
    /// It is somebody's camera and stopped where it is, as with a weak connection. A screen stands still
    /// whenever nothing moves on it, and that says nothing.
    private(set) var isStuck = false

    @ObservationIgnored let layer = AVSampleBufferDisplayLayer()
    @ObservationIgnored private var destination: FfiVideoDestination?
    @ObservationIgnored private var frames: CallFrames?
    /// The place in the app that has it, also while the window over other apps shows it.
    @ObservationIgnored private weak var home: CallPictureView.Holder?
    @ObservationIgnored private var isFloating = false
    private let call: FfiCall
    private let tile: FfiTileKey
    private let isOwn: Bool

    /// Nil when the call is over.
    ///
    /// The own camera's picture comes from the camera itself, and not over the network.
    init?(of tile: FfiTileKey, isOwn: Bool, in call: FfiCall) {
        (self.tile, self.isOwn, self.call) = (tile, isOwn, call)
        layer.videoGravity = .resizeAspect
        let frames = CallFrames(renderer: layer.sampleBufferRenderer) { [weak self] size in
            Task { @MainActor [weak self] in
                // The last one may arrive after the end.
                if self?.destination != nil { self?.size = size }
            }
        }
        let handle = tile.userId.withCString { user in
            papo_ios_call_picture(
                FfiConverterTypeFfiCall_lower(call), user, tile.kind == .screen, frames.screen)
        }
        guard handle != 0,
            let destination = try? FfiConverterTypeFfiVideoDestination_lift(handle)
        else { return nil }
        do {
            if isOwn {
                try call.bindLocalPreview(destination: destination)
            } else {
                try call.bindVideo(
                    userId: tile.userId, kind: tile.kind, destination: destination)
            }
        } catch {
            destination.release()
            return nil
        }
        (self.destination, self.frames) = (destination, frames)
    }

    /// Nothing more arrives, and what showed goes.
    func close() {
        guard let destination else { return }
        self.destination = nil
        if isOwn {
            try? call.unbindLocalPreview()
        } else {
            try? call.unbindVideo(userId: tile.userId, kind: tile.kind)
        }
        destination.release()
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
        size = nil
    }

    /// Shows in `holder` from now on. `floats` is whether that is the window over other apps, which goes
    /// before every place in the app until it lets go.
    fileprivate func show(in holder: CallPictureView.Holder, floats: Bool) {
        if floats { isFloating = true } else { home = holder }
        if floats || !isFloating { holder.hold(layer) }
    }

    fileprivate func letGo(floats: Bool) {
        guard floats else { return }
        isFloating = false
        home?.hold(layer)
    }

    /// Keeps `isStuck` right until the task is cancelled, for as long as the server sends the picture.
    func watch() async {
        guard !isOwn, tile.kind == .camera, let frames else { return }
        var (last, stillFor) = (frames.shown.load(ordering: .relaxed), 0)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            let now = frames.shown.load(ordering: .relaxed)
            stillFor = now == last ? stillFor + 1 : 0
            last = now
            let isStuck = size != nil && stillFor >= 2
            if self.isStuck != isStuck { self.isStuck = isStuck }
        }
    }
}

/// Where a picture shows. The place that asked last has it, and before all of them the window over
/// other apps.
struct CallPictureView: UIViewRepresentable {
    let picture: CallPicture
    var gravity = AVLayerVideoGravity.resizeAspect
    /// Whether this is in the window over other apps.
    var floats = false

    func makeUIView(context: Context) -> Holder { Holder() }

    func makeCoordinator() -> Shown { Shown() }

    func updateUIView(_ holder: Holder, context: Context) {
        let shown = context.coordinator
        if shown.picture !== picture { shown.picture?.letGo(floats: floats) }
        (shown.picture, shown.floats) = (picture, floats)
        picture.layer.videoGravity = gravity
        picture.show(in: holder, floats: floats)
    }

    static func dismantleUIView(_ holder: Holder, coordinator: Shown) {
        coordinator.picture?.letGo(floats: coordinator.floats)
    }

    /// What the view showed last.
    final class Shown {
        fileprivate var picture: CallPicture?
        fileprivate var floats = false
    }

    final class Holder: UIView {
        private weak var held: CALayer?

        func hold(_ picture: CALayer) {
            guard picture.superlayer !== layer else { return }
            // A picture of a camera that went off and on again comes in place of the one before.
            if held?.superlayer === layer { held?.removeFromSuperlayer() }
            held = picture
            layer.addSublayer(picture)
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let held, held.superlayer === layer else { return }
            // A layer without a view of its own would glide there.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            held.frame = bounds
            CATransaction.commit()
        }
    }
}
