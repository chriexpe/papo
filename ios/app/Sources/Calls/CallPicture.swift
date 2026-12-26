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
    @ObservationIgnored private(set) var destination: FfiVideoDestination?
    @ObservationIgnored private var frames: CallFrames?
    /// The place in the app that has it, also while the window over other apps shows it.
    @ObservationIgnored private weak var home: CallPictureView.Holder?
    @ObservationIgnored private var isFloating = false
    /// Whether it is somebody's camera, which comes over the network and never stands still.
    @ObservationIgnored private var isAlwaysMoving = false
    @ObservationIgnored private var unbind: () -> Void = {}

    /// Of a test of the camera outside of a call. Nil when the engine has no place for it.
    init?() {
        guard open(papo_ios_preview_picture) else { return nil }
    }

    /// Nil when the call is over.
    ///
    /// The own camera's picture comes from the camera itself, and not over the network.
    init?(of tile: FfiTileKey, isOwn: Bool, in call: FfiCall) {
        let isOpen = open { screen in
            tile.userId.withCString { user in
                papo_ios_call_picture(
                    FfiConverterTypeFfiCall_lower(call), user, tile.kind == .screen, screen)
            }
        }
        guard isOpen, let destination else { return nil }
        do {
            if isOwn {
                try call.bindLocalPreview(destination: destination)
                unbind = { try? call.unbindLocalPreview() }
            } else {
                try call.bindVideo(
                    userId: tile.userId, kind: tile.kind, destination: destination)
                unbind = { try? call.unbindVideo(userId: tile.userId, kind: tile.kind) }
            }
        } catch {
            destination.release()
            return nil
        }
        isAlwaysMoving = !isOwn && tile.kind == .camera
    }

    /// Has the engine make a destination that draws on the layer.
    private func open(_ make: (PapoScreen) -> UInt64) -> Bool {
        layer.videoGravity = .resizeAspect
        let frames = CallFrames(renderer: layer.sampleBufferRenderer) { [weak self] size in
            Task { @MainActor [weak self] in
                // The last one may arrive after the end.
                if self?.destination != nil { self?.size = size }
            }
        }
        let handle = make(frames.screen)
        guard handle != 0,
            let destination = try? FfiConverterTypeFfiVideoDestination_lift(handle)
        else { return false }
        (self.destination, self.frames) = (destination, frames)
        return true
    }

    /// Nothing more arrives, and what showed goes.
    func close() {
        guard let destination else { return }
        self.destination = nil
        unbind()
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

    /// `holder` is on the screen again, as when the page over it went, and nobody asks again for it.
    fileprivate func came(back holder: CallPictureView.Holder) {
        home = holder
        if !isFloating { holder.hold(layer) }
    }

    fileprivate func letGo(floats: Bool) {
        guard floats else { return }
        isFloating = false
        home?.hold(layer)
    }

    /// Keeps `isStuck` right until the task is cancelled, for as long as the server sends the picture.
    func watch() async {
        isStuck = false
        guard isAlwaysMoving, let frames else { return }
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
        holder.returning = floats ? nil : picture
        holder.gravity = gravity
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
        private weak var held: AVSampleBufferDisplayLayer?
        fileprivate var gravity = AVLayerVideoGravity.resizeAspect
        /// What it takes back when it is on the screen again. Another place may have had it meanwhile.
        fileprivate weak var returning: CallPicture?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { returning?.came(back: self) }
        }

        func hold(_ picture: AVSampleBufferDisplayLayer) {
            picture.videoGravity = gravity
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
