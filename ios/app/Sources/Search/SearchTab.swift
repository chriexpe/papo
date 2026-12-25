//! The tab of the search over all places: Apple's search button beside the tab bar, with the field that
//! opens over the keyboard. What is found under it is `PlaceResults`', and what the text means
//! `PlaceSearch`'s.

import PapoModel
import SwiftUI

/// Has nothing pushed over it: see `Navigation.open`.
struct SearchTab: View {
    @Environment(AppModel.self) private var model

    private var search: PlaceSearch { model.search }

    var body: some View {
        NavigationStack {
            PlaceResults(search: search) { page, home in
                model.navigation.open(page, home: home)
            }
            // As `placeBar` in the other places, but with the navigation bar, empty as it is. The field
            // belongs to that bar, and Apple does not say what becomes of it without one.
            .safeAreaBar(edge: .top) { TopPill { PlaceName("Search") } }
            .screenColour(.papoSidebar)
            // Here and not on the tab view, which would give every place a field.
            .searchable(text: typed, tokens: filters, prompt: "Search") { filter in
                Text(verbatim: search.account.map { filter.words(in: $0) } ?? "")
            }
            // Either would change what a filter means while it is typed.
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(of: .search) { search.messages?.submit() }
        }
    }

    // Apple's field tells nobody where its caret is. It is taken to be at the end, so that a filter is
    // offered what it can mean while it is typed.

    private var typed: Binding<String> {
        Binding {
            search.text.typed
        } set: { typed in
            search.write(SearchText(filters: search.text.filters, typing: typed))
        }
    }

    private var filters: Binding<[SettledFilter]> {
        Binding {
            search.text.filters
        } set: { filters in
            search.write(SearchText(filters: filters, typing: search.text.typed))
        }
    }
}
