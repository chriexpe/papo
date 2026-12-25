//! The lists of GIFs that there are, as a row of buttons. The one that shows is marked.

import PapoModel
import SwiftUI

struct GifListStrip: View {
    let shelf: GifShelf

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(shelf.lists, id: \.self) { list in button(list) }
            }
            .padding(.horizontal, 12)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(minHeight: 44)
        // Its height is that of the words, not what the GIFs leave.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func button(_ list: GifShelf.List) -> some View {
        let isShown = list == shelf.list
        return Button {
            shelf.show(list)
        } label: {
            Text(list.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isShown ? Color.papoLink : .papoMuted)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(
                    isShown ? Color.papoSelected : .clear,
                    in: .rect(cornerRadius: 11, style: .continuous)
                )
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .accessibilityIdentifier("gif-list")
    }
}

extension GifShelf.List {
    fileprivate var name: LocalizedStringKey {
        switch self {
        case .favorites: "Favorites"
        case .recent: "Recent"
        case .trending: "Trending"
        }
    }
}
