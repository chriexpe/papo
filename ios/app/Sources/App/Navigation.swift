//! Where the user is: the place under the tab bar, and the pages pushed over each place.

import PapoFFI
import PapoModel
import SwiftUI

enum Place: CaseIterable, Identifiable {
    case chats, direct, activity, servers

    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .chats: "Chats"
        case .direct: "Direct"
        case .activity: "Activity"
        case .servers: "Servers"
        }
    }

    var icon: String {
        switch self {
        case .chats: "hash"
        case .direct: "chat"
        case .activity: "bell"
        case .servers: "stack"
        }
    }
}

enum Page: Hashable {
    /// Opens at `message`, or at the newest one without it or when it is not found.
    case conversation(account: FfiAccountId, channelId: String, message: ConversationGoal? = nil)
}

@Observable
final class Navigation {
    var place = Place.chats
    private var pages: [Place: [Page]] = [:]

    /// The pages pushed over a place, the newest last.
    subscript(pagesOver place: Place) -> [Page] {
        get { pages[place, default: []] }
        set { pages[place] = newValue }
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
    func open(_ page: Page) {
        guard self[pagesOver: place].last != page else { return }
        self[pagesOver: place].append(page)
    }
}
