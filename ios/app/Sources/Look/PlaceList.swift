//! A place whose rows can be swiped or moved. It looks as `PlaceScreen` does.

import SwiftUI

/// iOS 26 swipes and moves rows only in a `List`, which would give them separators, margins, a ground
/// and a least height of its own. Headings are rows here as well: as those of a `Section` they would
/// stay at the top while the rest scrolls.
struct PlaceList<Title: View, Content: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let content: Content

    var body: some View {
        List {
            Group { content }
                .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // As high as `WhenSlow` while it shows nothing.
        .environment(\.defaultMinListRowHeight, 1)
        .placeBar { title }
    }
}
