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

    @ObservationIgnored let layer = AVSampleBufferDisplayLayer()
    @ObservationIgnored private var destination: FfiVideoDestination?
    private let call: FfiCall
    private let userId: String
    private let kind: FfiVideoKind

    init(of userId: String, kind: FfiVideoKind, in call: FfiCall) {
        (self.userId, self.kind, self.call) = (userId, kind, call)
        layer.videoGravity = .resizeAspect
        let frames = CallFrames(renderer: layer.sampleBufferRenderer) { [weak self] size in
            Task { @MainActor [weak self] in self?.size = size }
        }
        let handle = userId.withCString { user in
            papo_ios_call_picture(
                FfiConverterTypeFfiCall_lower(call), user, kind == .screen, frames.screen)
        }
        guard handle != 0,
            let destination = try? FfiConverterTypeFfiVideoDestination_lift(handle)
        else { return }
        self.destination = destination
        try? call.bindVideo(userId: userId, kind: kind, destination: destination)
    }

    /// Nothing more arrives, and what showed goes.
    func close() {
        try? call.unbindVideo(userId: userId, kind: kind)
        destination?.release()
        destination = nil
        layer.sampleBufferRenderer.flush(removingDisplayedImage: true)
        size = nil
    }
}

/// Where a picture shows. The place that asked last has it.
struct CallPictureView: UIViewRepresentable {
    let picture: CallPicture
    var gravity = AVLayerVideoGravity.resizeAspect

    func makeUIView(context: Context) -> Holder { Holder() }

    func updateUIView(_ holder: Holder, context: Context) {
        picture.layer.videoGravity = gravity
        holder.hold(picture.layer)
    }

    final class Holder: UIView {
        private weak var held: CALayer?

        func hold(_ picture: CALayer) {
            guard picture.superlayer !== layer else { return }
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
