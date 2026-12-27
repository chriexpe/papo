//! Where the user is: the place under the tab bar, and the pages pushed over each place. The search is
//! a place without pages: what it finds opens where it belongs, and going back leads to the search.

import PapoFFI
import PapoModel
import SwiftUI

enum Place: Identifiable {
    case chats, direct, activity, servers, search

    /// Those that share the tab bar. The search has a button of its own beside it.
    static let listed: [Place] = [.chats, .direct, .activity, .servers]

    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .chats: "Chats"
        case .direct: "Direct"
        case .activity: "Activity"
        case .servers: "Servers"
        case .search: "Search"
        }
    }

    var icon: String {
        switch self {
        case .chats: "hash"
        case .direct: "chat"
        case .activity: "bell"
        case .servers: "stack"
        case .search: "search"
        }
    }
}

enum Page: Hashable {
    /// Opens at `message`. Without it, or when it is not found, at the newest one, or where the
    /// person left it if they set that.
    case conversation(account: FfiAccountId, channelId: String, message: ConversationGoal? = nil)
    /// With the row that the search leads to.
    case settings(SettingsPlace, account: FfiAccountId, sought: Setting? = nil)
    /// The settings of a server, at one of their pages or at the list of them.
    case managing(ManagingPage?, account: FfiAccountId)
    /// One channel or category in the settings of a server.
    case managedChannel(String, account: FfiAccountId)
    /// One role of a server, at its own page or at the people who have it.
    case role(String, RolePlace, account: FfiAccountId)
    /// One webhook of a server. Its token is not in here: `ServerWebhooks` hands it over.
    case webhook(id: String, account: FfiAccountId)
    /// The form for a recovery link. The link is not in here: `AppModel` hands it over.
    case recovery

    /// Whose page it is. Nil for one that needs no account.
    var account: FfiAccountId? {
        switch self {
        case .conversation(let account, _, _), .settings(_, let account, _),
            .managing(_, let account), .managedChannel(_, let account),
            .role(_, _, let account), .webhook(_, let account):
            account
        case .recovery: nil
        }
    }
}

@Observable
final class Navigation {
    var place = Place.chats {
        didSet { if place != oldValue { tellSearch() } }
    }
    private var pages: [Place: [Page]] = [:]
    /// Over which place there is something that the search found.
    @ObservationIgnored private var resultPlace: Place?
    private let search: PlaceSearch

    init(search: PlaceSearch) { self.search = search }

    /// The pages pushed over a place, the newest last.
    subscript(pagesOver place: Place) -> [Page] {
        get { pages[place, default: []] }
        set {
            pages[place] = newValue
            if newValue.isEmpty, place == resultPlace { self.place = .search }
        }
    }

    /// Where the last page is. Whatever is presented over the app changes nothing here, and every way
    /// from one page to another does.
    var position: Position { Position(place: place, depth: self[pagesOver: place].count) }

    struct Position: Equatable {
        let place: Place
        let depth: Int
    }

    /// Does nothing for the page that is on top: a second tap on the way there would put it there
    /// twice.
    ///
    /// From the search the page opens over `home`. Over the search itself, whose tab bar holds its
    /// field, a page that hides the bar is reported to leave the field at the top of the screen.
    func open(_ page: Page, home: Place = .chats) {
        guard place != .search else {
            resultPlace = home
            self[pagesOver: home] = [page]
            place = home
            return
        }
        guard self[pagesOver: place].last != page else { return }
        self[pagesOver: place].append(page)
    }

    /// Opens the page over a place of its own, wherever the person is.
    func open(_ page: Page, over place: Place) {
        self.place = place
        open(page)
    }

    /// Shows a place without the pages over it.
    func showRoot(of place: Place) {
        // What the search found goes with them, and the person does not go back to it.
        if place == resultPlace {
            resultPlace = nil
            search.close()
        }
        self[pagesOver: place] = []
        self.place = place
    }

    /// Takes a page away, and those that were opened from it, because what it shows is gone. Does
    /// nothing for a page that is not there.
    func close(_ page: Page) {
        for (place, pages) in pages {
            guard let index = pages.firstIndex(of: page) else { continue }
            self[pagesOver: place] = Array(pages[..<index])
        }
    }

    /// Takes the pages of an account that signs out from over every place. The place stays.
    func close(pagesOf account: FfiAccountId) {
        pages = pages.mapValues { $0.filter { $0.account != account } }
    }

    private func tellSearch() {
        if place == .search {
            resultPlace = nil
            search.show()
        } else if place == resultPlace {
            search.leaveForResult()
        } else {
            resultPlace = nil
            search.close()
        }
    }
}
