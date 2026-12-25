//! The places under Apple's tab bar, each with its own stack of pages.

import PapoModel
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    /// The app went to the background since it was last in front. Control Center only covers it.
    @State private var wasAway = false

    var body: some View {
        @Bindable var navigation = model.navigation
        TabView(selection: $navigation.place) {
            ForEach(Place.listed) { place in
                Tab(place.name, image: place.icon, value: place) {
                    PlaceStack(place: place) { screen(place) }
                }
                .badge(badge(place))
            }
            Tab(Place.search.name, image: Place.search.icon, value: Place.search, role: .search) {
                screen(.search)
            }
        }
        // With this the search is a round button beside the others, and its field opens over the
        // keyboard. Without it iOS 27 puts the search among the others, with the field at the top.
        .tabViewSearchActivation(.searchTabSelection)
        .overlay(alignment: .top) { OutcomePill(outcomes: model.outcomes) }
        .task { await model.follow() }
        .onChange(of: phase) { _, phase in
            switch phase {
            // A connection may have died while the app was suspended.
            case .active:
                model.accounts.reconnectAll()
                if wasAway { Task { await model.activity.reload() } }
                wasAway = false
            case .background:
                wasAway = true
                finishWork()
            default: break
            }
        }
    }

    @ViewBuilder private func screen(_ place: Place) -> some View {
        switch place {
        case .chats: ChatsScreen()
        case .direct: DirectScreen()
        case .activity: ActivityScreen()
        case .servers: ServersScreen()
        case .search: SearchTab()
        }
    }

    /// Direct counts the unread messages of every account, Activity their unread notifications as far
    /// as they are loaded, and Servers the mentions on the servers that Chats does not show.
    private func badge(_ place: Place) -> Text? {
        let unread: UnreadBadge =
            switch place {
            case .chats, .search: .none
            case .direct: model.direct.badge(open: model.open)
            case .activity: model.activity.badge
            case .servers: model.badges.elsewhere(than: model.shown.server?.id)
            }
        return unread.count.map { Text(verbatim: $0) }
    }

    private func finishWork() {
        BackgroundTime.finish {
            await model.open.saveDrafts()
            await model.open.finishSending()
        }
    }
}

/// One place with the pages pushed over it.
private struct PlaceStack<Root: View>: View {
    let place: Place
    @ViewBuilder let root: Root

    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var navigation = model.navigation
        NavigationStack(path: $navigation[pagesOver: place]) {
            root
                .background(SwipeBack())
                // The place decides, not the page: then the bar returns together with the place.
                .toolbarVisibility(
                    navigation[pagesOver: place].isEmpty ? .visible : .hidden, for: .tabBar
                )
                .navigationDestination(for: Page.self) { page in screen(page) }
        }
    }

    @ViewBuilder private func screen(_ page: Page) -> some View {
        switch page {
        case .conversation(let account, let channelId, let message):
            ConversationScreen(account: account, channelId: channelId, message: message)
        }
    }
}
