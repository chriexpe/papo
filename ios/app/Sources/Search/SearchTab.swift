//! The tab of the search over all places: Apple's search button beside the tab bar, with the field that
//! opens over the keyboard. What is found under it is `PlaceResults`', and what the text means
//! `PlaceSearch`'s.

import PapoModel
import SwiftUI

/// Has nothing pushed over it: see `Navigation.open`.
struct SearchTab: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            PlaceResults(search: model.search) { page, home in
                model.navigation.open(page, home: home)
            }
            // As `placeBar` in the other places, but with the navigation bar, empty as it is. The field
            // belongs to that bar, and Apple does not say what becomes of it without one.
            .safeAreaBar(edge: .top) { TopPill { PlaceName("Search") } }
            .movesWithCall()
            .screenGround(.sidebar)
        }
    }
}

extension View {
    /// For the tab view, which gives its search tab the field and no other tab.
    ///
    /// As the search starts when the tab is chosen, iOS shows it as a round button beside the others
    /// and opens the field over the keyboard. Otherwise iOS 27 would put it among the others, with the
    /// field at the top. No tab may have the role `prominent`, which would take that place.
    func searchesPlaces(with search: PlaceSearch) -> some View {
        modifier(PlaceSearchField(search: search))
            .tabViewSearchActivation(.searchTabSelection)
    }
}

private struct PlaceSearchField: ViewModifier {
    let search: PlaceSearch

    @State private var isOpen = false
    @FocusState private var isFocused: Bool
    /// From when the app opens the field until iOS has put the caret into it.
    @State private var isReopening = false

    func body(content: Content) -> some View {
        content
            // For every other field in the app, which are all inside.
            .textInputAutocapitalization(nil)
            .autocorrectionDisabled(false)
            .searchable(
                text: typed, tokens: filters, isPresented: $isOpen, prompt: "Search"
            ) { filter in
                Text(verbatim: search.account.map { filter.words(in: $0) } ?? "")
            }
            .searchFocused($isFocused)
            // Either would change what a filter means while it is typed.
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(of: .search) { search.messages?.submit() }
            .task(id: search.isShowing) { await reopenOnTheWayBack() }
            .onChange(of: isFocused) { keepTheKeyboardAway() }
            // Of another server's search it can be fewer.
            .onChange(of: search.messages?.beginnings ?? 0) { before, now in
                if now > before { isFocused = true }
            }
    }

    /// iOS opens the field only when the person chooses the tab. When the app goes back to it from
    /// something that was found, a closed field would be at the top of the screen, over the title.
    /// While the tab shows, the field is never closed from here: with that iOS leaves the tab.
    private func reopenOnTheWayBack() async {
        guard search.isShowing else {
            // iOS 26 does not say that it closed the field when the app left the tab, and would then
            // take a request to open it for no change.
            if #unavailable(iOS 27) { isOpen = false }
            return
        }
        guard !search.text.isEmpty else { return }
        defer { isReopening = false }
        do {
            // iOS takes no notice before the tab is on the screen.
            try await Task.sleep(for: .milliseconds(100))
            isReopening = true
            isOpen = true
            try await Task.sleep(for: .milliseconds(400))
            // The caret opens a field that is still closed.
            if isReopening { isFocused = true }
            try await Task.sleep(for: .milliseconds(400))
            if isReopening { isFocused = false }
        } catch {
            // The person went on to something else.
        }
    }

    /// With the field iOS opens the keyboard, which would cover what the person comes back to.
    private func keepTheKeyboardAway() {
        guard isReopening, isFocused, isOpen else { return }
        isReopening = false
        isFocused = false
    }

    // Apple's field tells nobody where its caret is. It is taken to be at the end, so that a filter is
    // offered what it can mean while it is typed.

    private var typed: Binding<String> {
        Binding {
            search.fieldText.typed
        } set: { typed in
            search.write(SearchText(filters: search.text.filters, typing: typed))
        }
    }

    private var filters: Binding<[SettledFilter]> {
        Binding {
            search.fieldText.filters
        } set: { filters in
            search.write(SearchText(filters: filters, typing: search.text.typed))
        }
    }
}
