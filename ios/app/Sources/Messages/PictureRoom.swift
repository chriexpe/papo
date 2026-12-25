//! The room of one picture in a row: as large as the picture will be, or a tile that its row lays out,
//! whatever is in it now.

import PapoFFI
import PapoModel
import SwiftUI

struct PictureRoom<Content: View>: View {
    let size: FfiMediaSize
    /// Whether it takes the room that it is offered, which the picture then fills.
    var isTile = false
    @ViewBuilder let content: (PictureBox) -> Content

    var body: some View {
        PictureLayout(size: isTile ? nil : size) {
            GeometryReader { room in
                content(
                    isTile
                        ? PictureBox(size: room.size, fit: .fill)
                        : PictureBox(size, columnWidth: room.size.width)
                )
                .frame(width: room.size.width, height: room.size.height)
            }
        }
        .background(Color.papoTile)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
    }
}

private nonisolated struct PictureLayout: Layout {
    /// The picture's. Nil for a tile.
    let size: FfiMediaSize?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        size.map { PictureBox($0, columnWidth: proposal.width ?? .infinity).size }
            ?? proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// A picture in the whole of its room.
struct DrawnPicture: View {
    let image: UIImage
    let fit: FfiMediaFit

    var body: some View {
        // The colour takes the room and the picture lies on it, since a picture that fills its
        // room asks for more than that.
        Color.clear
            .overlay {
                Image(uiImage: image).resizable()
                    .aspectRatio(contentMode: fit == .fill ? .fill : .fit)
            }
            .clipped()
            .contentShape(.rect)
    }
}

/// Words in a picture's room, with something to do about them where there is. A room that is too
/// low for all of it keeps the button, which is what the person needs.
struct PictureNote: View {
    let icon: String
    let words: LocalizedStringKey
    let button: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        ViewThatFits {
            VStack(spacing: 4) {
                Image(decorative: icon).foregroundStyle(Color.papoMuted)
                label
                control
            }
            HStack(spacing: 12) {
                label
                control
            }
            control
            // Even the button's words are too long.
            Button(action: action) { Image(icon).frame(width: 44, height: 44) }
                .accessibilityLabel(button)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Also where there is no room to show the words.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(words)
    }

    private var label: some View {
        Text(words).font(.subheadline).foregroundStyle(Color.papoMuted)
    }

    private var control: some View {
        Button(action: action) {
            Text(button).font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
    }
}
