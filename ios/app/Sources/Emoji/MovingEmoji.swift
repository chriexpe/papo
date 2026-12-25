//! One of the server's emoji that moves when its file does. It stands still while the grid that it is
//! in scrolls, and goes on from there. Its first image shows in any case.

import ImageIO
import PapoFFI
import PapoModel
import SwiftUI

/// Whether the emoji of a grid may move.
@Observable
final class EmojiMotion {
    fileprivate private(set) var isPaused = false
    @ObservationIgnored private var resuming: Task<Void, Never>?

    func follow(isScrolling: Bool) {
        resuming?.cancel()
        guard !isScrolling else {
            isPaused = true
            return
        }
        resuming = Task {
            // Often the next swipe comes at once.
            guard (try? await Task.sleep(for: .milliseconds(120))) != nil else { return }
            isPaused = false
        }
    }
}

struct MovingEmoji: View {
    let emojiId: String
    let side: CGFloat
    let account: OpenAccount
    let motion: EmojiMotion

    @Environment(\.accessibilityPlayAnimatedImages) private var playsImages
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var file: Data?
    @State private var latest: Pictures.Frame?

    private var moves: Bool { playsImages && !reducesMotion && !motion.isPaused }

    var body: some View {
        ZStack {
            if let latest {
                Image(uiImage: latest.image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: side, height: side)
            } else {
                EmojiPicture(emojiId: emojiId, side: side, account: account)
            }
        }
        .task(id: moves) {
            if moves { await move() }
        }
        // A row that scrolled away may be kept, and a file is large beside its picture.
        .onDisappear {
            file = nil
            latest = nil
        }
    }

    private func move() async {
        if file == nil, let source = account.emojis[emojiId]?.source {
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
