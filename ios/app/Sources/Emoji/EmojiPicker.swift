//! Every emoji to pick from: a search, the sections, and the grid. What a pick does, and what this
//! stands in, is the caller's.

import PapoFFI
import PapoModel
import SwiftUI

struct EmojiPicker: View {
    private let account: OpenAccount
    private let isSearchFocused: FocusState<Bool>.Binding
    private let pick: (FfiReactionEmoji) -> Void
    private let pulled: ((_ isUp: Bool) -> Void)?

    @Environment(AppModel.self) private var model
    @State private var shelf: EmojiShelf
    @State private var position = ScrollPosition(edge: .top)
    @State private var current: EmojiSection?

    /// `pulled` hears that a finger has pulled the grid up, or down from its beginning. A sheet of
    /// Apple's sees that by itself.
    init(
        account: OpenAccount, isSearchFocused: FocusState<Bool>.Binding,
        pick: @escaping (FfiReactionEmoji) -> Void, pulled: ((_ isUp: Bool) -> Void)? = nil
    ) {
        self.account = account
        self.isSearchFocused = isSearchFocused
        self.pick = pick
        self.pulled = pulled
        _shelf = State(initialValue: EmojiShelf(of: account))
    }

    var body: some View {
        let rows = shelf.rows
        if let server = model.face(of: account.id) {
            VStack(spacing: 0) {
                PickerSearchField(
                    prompt: "Search emoji", query: $shelf.query, isFocused: isSearchFocused,
                    identifier: "emoji-search"
                ) {}
                .padding(.horizontal, 12)
                if !shelf.isSearching {
                    EmojiSectionStrip(
                        sections: rows.sections, current: current ?? rows.sections.first,
                        server: server
                    ) { section in
                        go(to: section, in: rows)
                    }
                    .padding(.top, 4)
                }
                if rows.rows.isEmpty {
                    nothingFound
                } else {
                    EmojiGrid(
                        rows: rows, account: account, server: server, position: $position,
                        current: $current, pick: pick, pulled: pulled)
                }
            }
            // What is found next starts at the top again, and so does everything after a search.
            .onChange(of: shelf.query) {
                position.scrollTo(edge: .top)
                // A search that finds nothing takes the grid away, and a new one does not say where
                // it begins.
                current = nil
            }
        }
    }

    private var nothingFound: some View {
        Text("No emoji match “\(shelf.query)”")
            .font(.subheadline)
            .foregroundStyle(Color.papoMuted)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityIdentifier("emoji-none")
    }

    /// At once: what lies between would have to be drawn on the way.
    private func go(to section: EmojiSection, in rows: EmojiRows) {
        guard let row = rows.start(of: section) else { return }
        position.scrollTo(y: CGFloat(row) * EmojiGrid.rowHeight)
    }
}
