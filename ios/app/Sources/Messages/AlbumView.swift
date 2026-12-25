//! Several pictures of one message, side by side in one room. The last cell counts those that have no
//! cell, and a tap on any of them shows all of them in the viewer.

import PapoFFI
import PapoModel
import SwiftUI

struct AlbumView: View {
    let pictures: [FfiAttachment]
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var covers = PictureCovers()

    var body: some View {
        AlbumRoom(count: pictures.count) { cell, album, box in
            if album.counts(in: cell) {
                AlbumRest(
                    picture: pictures[cell], more: album.more, box: box, covers: covers,
                    account: account
                ) { place in
                    open(album.picture(tapped: cell), nil, place)
                }
            } else {
                ReceivedPicture(
                    attachment: pictures[cell],
                    name: pictures[cell].kind.pictureName(at: cell, of: pictures.count), box: box,
                    covers: covers, account: account
                ) { image, place in
                    open(cell, image, place)
                }
            }
        }
    }

    private func open(_ picture: Int, _ image: UIImage?, _ place: ScreenPlace.Mark) {
        PictureViewer.show(
            PictureViewer.Showing(
                pictures: pictures, first: picture, preview: image, place: place, covers: covers,
                account: account),
            model: model)
    }
}

/// The cell that counts the pictures without one, over a picture of its own.
private struct AlbumRest: View {
    let picture: FfiAttachment
    let more: Int
    let box: PictureBox
    let covers: PictureCovers
    let account: OpenAccount
    let open: (ScreenPlace.Mark) -> Void

    @Environment(\.displayScale) private var scale
    @State private var place = ScreenPlace.Mark()

    var body: some View {
        Button {
            open(place)
        } label: {
            ZStack {
                // A covered one is uncovered in the viewer: there is no room for the question here.
                if !covers.hide(picture) {
                    LoadedPicture(
                        requests: account.requests(
                            for: picture.pictures(in: box, scale: scale), of: picture.mediaSize,
                            in: box, scale: scale),
                        account: account
                    ) { phase in
                        if case .shown(let image) = phase { DrawnPicture(image: image, fit: .fill) }
                    }
                }
                Color.black.opacity(0.6)
                AlbumCount(more: more)
            }
            .background { ScreenPlace(mark: place) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(more) more images")
        .accessibilityIdentifier("album-rest")
    }
}

/// How many pictures have no cell.
struct AlbumCount: View {
    let more: Int

    var body: some View {
        Text(verbatim: "+\(more)")
            .font(.title2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }
}

/// The cells of an album of so many pictures. Its height never depends on what is in them.
struct AlbumRoom<Cell: View>: View {
    let count: Int
    @ViewBuilder let cell: (_ cell: Int, _ album: AlbumBox, _ box: PictureBox) -> Cell

    var body: some View {
        // How many cells there are, and which of them counts the rest, is the same at any width.
        if let album = AlbumBox(count: count, columnWidth: .infinity) {
            AlbumLayout(count: count) {
                ForEach(album.cells.indices, id: \.self) { index in
                    GeometryReader { room in
                        cell(index, album, PictureBox(size: room.size, fit: .fill))
                            .frame(width: room.size.width, height: room.size.height)
                    }
                    .background(Color.papoTile)
                    .clipped()
                }
            }
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
        }
    }
}

private nonisolated struct AlbumLayout: Layout {
    let count: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        album(proposal)?.size ?? .zero
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        // From the proposal again: the album's own width is rounded and would give another height.
        guard let album = album(proposal) else { return }
        for (subview, cell) in zip(subviews, album.cells) {
            subview.place(
                at: CGPoint(x: bounds.minX + cell.minX, y: bounds.minY + cell.minY),
                proposal: ProposedViewSize(cell.size))
        }
    }

    private func album(_ proposal: ProposedViewSize) -> AlbumBox? {
        AlbumBox(count: count, columnWidth: proposal.width ?? .infinity)
    }
}
