//! A GIF in a message. It moves while at least half of it is on the screen and the list is at rest, and
//! stands still wherever a message is only shown again. Where it cannot move, "GIF" says what it is.

import PapoFFI
import PapoModel
import SwiftUI

struct MovingGif: View {
    let gif: MessageMedia
    /// Shows until the GIF itself is there.
    let still: UIImage
    let fit: FfiMediaFit
    /// Says where on the screen it is.
    let place: ScreenPlace.Mark
    let account: OpenAccount

    @Environment(\.listMotion) private var list
    @Environment(\.accessibilityPlayAnimatedImages) private var playsImages
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isSeen = false

    private var canMove: Bool {
        list != nil && playsImages && !reducesMotion && !gif.isTooLargeToMove
    }

    private var motion: ImageMotion {
        guard let list, canMove, isSeen else { return .still }
        return list.isFlying || list.isHalted ? .paused : .moving
    }

    var body: some View {
        MovingImage(source: gif.original, motion: motion, account: account) { image in
            DrawnPicture(image: image ?? still, fit: fit)
        }
        // A card can get another picture.
        .id(gif.original)
        .overlay(alignment: .bottomLeading) {
            if !canMove { PictureBadge { Text("GIF") } }
        }
        .onAppear { list?.lookSoon() }
        .onChange(of: list?.rests) {
            guard let list else { return }
            isSeen = place.frame?.isHalfInside(list.room) ?? false
        }
    }
}
