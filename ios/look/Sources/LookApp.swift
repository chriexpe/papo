//! The design demo: Papo's top pill over Apple's own tab bar, with sample people and messages. It
//! uses no SDK and no network.

import SwiftUI

@main
struct LookApp: App {
    @State private var model = LookModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(.papoLink)
                .preferredColorScheme(model.theme.colorScheme)
        }
    }
}

/// The four places under Apple's tab bar.
struct RootView: View {
    @Environment(LookModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.place) {
            ForEach(Place.allCases) { place in
                Tab(place.name, image: place.icon, value: place) {
                    PlaceStack(place: place) { screen(place) }
                }
                .badge(place.badge)
            }
        }
    }

    @ViewBuilder private func screen(_ place: Place) -> some View {
        switch place {
        case .chats: ChatsScreen()
        case .direct: DirectScreen()
        case .activity: ActivityScreen()
        case .servers: ServersScreen()
        }
    }
}
