//! The place in a row where the video plays. SwiftUI cannot put a view controller into a row of a UIKit
//! list, and its own `VideoPlayer` is one, so a plain view takes `PlayingVideo`'s player in.

import SwiftUI

struct VideoScreen: UIViewRepresentable {
    let video: PlayingVideo
    /// Apple's buttons come and go with a tap, which does its work all the same.
    let tapped: () -> Void

    func makeUIView(context: Context) -> Host { Host(video, tapped: tapped) }

    func updateUIView(_ host: Host, context: Context) {}

    final class Host: UIView {
        private let video: PlayingVideo
        private var taps: TapWatch?

        init(_ video: PlayingVideo, tapped: @escaping () -> Void) {
            self.video = video
            super.init(frame: .zero)
            taps = TapWatch(on: self, tapped: tapped)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not made from a nib") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { video.hide(from: self) } else { video.show(in: self) }
        }
    }
}
