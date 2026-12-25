//! GIFs to pick from: a search at GIPHY, the lists, and the GIFs of the one that is chosen. A pick sends
//! one; how that goes, and what this stands in, is the caller's.

import PapoModel
import SwiftUI

struct GifPicker: View {
    private let account: OpenAccount
    private let isSearchFocused: FocusState<Bool>.Binding
    private let pick: (LibraryGif) -> Void
    private let pulled: (_ isUp: Bool) -> Void

    @State private var shelf: GifShelf

    /// `pulled` hears that a finger has pulled the GIFs up, or down from their beginning.
    init(
        account: OpenAccount, reachesGiphy: Bool, isSearchFocused: FocusState<Bool>.Binding,
        pick: @escaping (LibraryGif) -> Void, pulled: @escaping (_ isUp: Bool) -> Void
    ) {
        self.account = account
        self.isSearchFocused = isSearchFocused
        self.pick = pick
        self.pulled = pulled
        _shelf = State(initialValue: GifShelf(of: account, reachesGiphy: reachesGiphy))
    }

    var body: some View {
        VStack(spacing: 0) {
            if shelf.canSearch { search } else { noSearch }
            if !shelf.isSearching { GifListStrip(shelf: shelf).padding(.top, 4) }
            switch shelf.content {
            case .gifs:
                GifGrid(shelf: shelf, account: account, pick: pick, pulled: pulled)
                    // Another list starts at its top.
                    .id(shelf.isSearching ? nil : shelf.list)
            case .loading:
                ProgressView()
                    .accessibilityLabel("Loading GIFs")
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            case .empty(let list):
                if let words = list.wordsForNone { note(Text(words)) }
            case .noneFound(let search):
                note(Text("No GIFs for “\(search)”"))
            case .failed:
                GiphyFailure(retry: shelf.retry)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { shelf.show(shelf.list) }
    }

    private var search: some View {
        PickerSearchField(
            prompt: "Search GIPHY", query: $shelf.query, isFocused: isSearchFocused,
            identifier: "gif-search"
        ) {
            // GIPHY asks for this wherever its search is, also while something is typed.
            Text("Powered by GIPHY")
                .font(.caption2)
                .foregroundStyle(Color.papoMuted)
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.leading, 8)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.papoMuted.opacity(0.4)).frame(width: 1, height: 20)
                }
                .padding(.trailing, 12)
                .layoutPriority(1)
        }
        .padding(.horizontal, 12)
    }

    private var noSearch: some View {
        Text("GIF search isn’t set up in this build. Favorites and recent GIFs still work.")
            .font(.footnote)
            .foregroundStyle(Color.papoMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .accessibilityIdentifier("gif-no-search")
    }

    private func note(_ words: Text) -> some View {
        words
            .font(.subheadline)
            .foregroundStyle(Color.papoMuted)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityIdentifier("gif-none")
    }
}

/// GIPHY could not be reached, for the first GIFs or for more of them.
struct GiphyFailure: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("Couldn’t reach GIPHY.").font(.subheadline).foregroundStyle(Color.papoMuted)
            LinkButton(name: "Retry", action: retry).tint(.papoLink)
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity)
    }
}

extension GifShelf.List {
    /// Nil where that is not worth a word.
    fileprivate var wordsForNone: LocalizedStringKey? {
        switch self {
        case .favorites: "Tap the star on a GIF to keep it here."
        case .recent: "The GIFs you send appear here."
        case .trending: nil
        }
    }
}
