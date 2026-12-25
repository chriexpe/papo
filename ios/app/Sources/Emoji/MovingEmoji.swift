//! One of the server's emoji that moves when its file does. It stands still while the grid that it is
//! in scrolls, and goes on from there. Its first image shows in any case.

import PapoFFI
import PapoModel
import SwiftUI

/// Whether the emoji of a grid may move.
@Observable
final class EmojiMotion {
    private(set) var isPaused = false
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

    private var moves: Bool { playsImages && !reducesMotion && !motion.isPaused }

    var body: some View {
        MovingImage(
            source: account.emojis[emojiId]?.source, motion: moves ? .moving : .paused,
            account: account
        ) { image in
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: side, height: side)
            } else {
                EmojiPicture(emojiId: emojiId, side: side, account: account)
            }
        }
    }
}
