//! A picture that moves when its file does: one of a server's emoji, or a GIF. It loads the file only
//! once it may move, and starts and stops as it is told. Whether it may is the caller's to say.

import ImageIO
import PapoFFI
import PapoModel
import SwiftUI

enum ImageMotion {
    case moving
    /// Stands at the image that it has come to, and goes on from there.
    case paused
    /// Shows its still picture, and lets go of the file, which is large beside that.
    case still
}

struct MovingImage<Content: View>: View {
    /// The file itself. One that is no longer there never moves.
    let source: FfiMediaSource?
    let motion: ImageMotion
    let account: OpenAccount
    /// Draws the image that it has come to. Until there is one, and for a file that has only one, it
    /// gets nil and draws the still picture.
    @ViewBuilder let content: (UIImage?) -> Content

    @State private var file: Data?
    @State private var latest: Pictures.Frame?

    var body: some View {
        ZStack { content(latest?.image) }
            .task(id: motion) {
                switch motion {
                case .moving: await move()
                case .paused: break
                case .still: letGo()
                }
            }
            // A row that scrolled away may be kept.
            .onDisappear(perform: letGo)
    }

    private func letGo() {
        file = nil
        latest = nil
    }

    private func move() async {
        if file == nil, let source {
            let loaded = try? await account.session.pictureData(source)
            // It comes all the same when the row has gone meanwhile, which would then keep it.
            guard !Task.isCancelled else { return }
            file = loaded
        }
        guard let file else { return }
        for await frame in Pictures.frames(of: file, from: latest?.number ?? 0) { latest = frame }
    }
}

extension Pictures {
    fileprivate struct Frame {
        /// Its place among the images of the file.
        let number: Int
        let image: UIImage
    }

    /// As `images`, from one of them on. None comes from what has only one, or cannot be moved.
    fileprivate static func frames(of file: Data, from start: Int) -> AsyncStream<Frame> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { frames in
            guard let source = CGImageSourceCreateWithData(file as CFData, nil),
                CGImageSourceGetCount(source) > 1
            else { return frames.finish() }
            let options = [kCGImageAnimationStartIndex: start]
            let status = CGAnimateImageDataWithBlock(file as CFData, options as CFDictionary) {
                number, image, stop in
                let frame = Frame(number: number, image: UIImage(cgImage: image))
                if case .terminated = frames.yield(frame) { stop.pointee = true }
            }
            if status != noErr { frames.finish() }
        }
    }
}
