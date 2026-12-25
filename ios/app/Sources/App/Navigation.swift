//! Where the user is: the place under the tab bar, and the pages pushed over each place.

import PapoFFI
import SwiftUI

enum Place: CaseIterable, Identifiable {
    case chats, direct, servers

    var id: Self { self }

    var name: LocalizedStringKey {
        switch self {
        case .chats: "Chats"
        case .direct: "Direct"
        case .servers: "Servers"
        }
    }

    var icon: String {
        switch self {
        case .chats: "hash"
        case .direct: "chat"
        case .servers: "stack"
        }
    }
}

enum Page: Hashable {
    /// Opens at `message` when this device can find it, else at the newest one.
    case conversation(account: FfiAccountId, channelId: String, message: String? = nil)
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

    func open(_ page: Page) {
        self[pagesOver: place].append(page)
    }
}
