//! GIFs in two columns, each as high as its shape asks for before anything of it is loaded. They move
//! while they are on the screen and nobody scrolls.

import PapoFFI
import PapoModel
import SwiftUI

struct GifGrid: View {
    let shelf: GifShelf
    let account: OpenAccount
    let pick: (LibraryGif) -> Void
    let pulled: (_ isUp: Bool) -> Void

    @State private var motion = EmojiMotion()

    private static let gap: CGFloat = 4

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: Self.gap) {
                let columns = GifColumns(shelf.gifs).columns
                ForEach(columns.indices, id: \.self) { column in
                    LazyVStack(spacing: Self.gap) {
                        ForEach(columns[column]) { tile in
                            GifTile(gif: tile.gif, account: account, motion: motion) {
                                pick(tile.gif)
                            }
                            .aspectRatio(1 / tile.height, contentMode: .fit)
                            .onAppear { shelf.reached(tile.id) }
                        }
                    }
                    // Also of a column that has none.
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            more.padding(.bottom, 12)
        }
        .pickerScrolling(motion: motion, pulled: pulled)
        .fadingTop(height: 10)
    }

    @ViewBuilder private var more: some View {
        switch shelf.paging {
        case .idle: EmptyView()
        case .loading: ProgressView().accessibilityLabel("Loading more").padding(.top, 16)
        case .failed: GiphyFailure(retry: shelf.retry)
        }
    }
}

private struct GifTile: View {
    let gif: LibraryGif
    let account: OpenAccount
    let motion: EmojiMotion
    let pick: () -> Void

    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityPlayAnimatedImages) private var playsImages
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isSeen = false

    var body: some View {
        GeometryReader { room in
            let box = PictureBox(size: room.size, fit: .fill)
            LoadedPicture(
                requests: account.requests(
                    for: [gif.tileSource], of: gif.size, in: box, scale: scale),
                account: account
            ) { phase in
                switch phase {
                case .loading:
                    Color.clear
                case .shown(let still):
                    button(showing: still).overlay(alignment: .topTrailing) {
                        GifStar(gif: .library(gif), room: box.size, account: account)
                    }
                case .failed(let retry):
                    PictureNote(
                        icon: "image-off", words: "Image unavailable", button: "Retry",
                        action: retry)
                }
            }
            .frame(width: room.size.width, height: room.size.height)
        }
        .background(Color.papoTile)
        .clipShape(.rect(cornerRadius: 4, style: .continuous))
        .onScrollVisibilityChange(threshold: 0.5) { isSeen = $0 }
    }

    private func button(showing still: UIImage) -> some View {
        Button(action: pick) {
            MovingImage(source: gif.tileSource, motion: imageMotion, account: account) { image in
                DrawnPicture(image: image ?? still, fit: .fill)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(gif.title.isEmpty ? Text("GIF") : Text("GIF, \(gif.title)"))
        .accessibilityHint("Sends it at once")
        .accessibilityIdentifier("gif-tile")
    }

    private var imageMotion: ImageMotion {
        guard playsImages, !reducesMotion, isSeen else { return .still }
        return motion.isPaused ? .paused : .moving
    }
}
