//! The pages pushed over a place, and the navigation that every place shares.

import SwiftUI

enum Page: Hashable {
    case conversation(Channel)
    case you, appearance
    case server(Server)
}

/// One place under the tab bar with the pages pushed over it.
struct PlaceStack<Root: View>: View {
    let place: Place
    @ViewBuilder let root: Root

    @Environment(LookModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model[pagesOver: place]) {
            root
                .background(SwipeBack())
                // The place decides, not the page: then the bar returns together with the place.
                .toolbarVisibility(
                    model[pagesOver: place].isEmpty ? .visible : .hidden, for: .tabBar
                )
                .navigationDestination(for: Page.self) { page in screen(page) }
        }
    }

    @ViewBuilder private func screen(_ page: Page) -> some View {
        switch page {
        case .conversation(let channel): ConversationScreen(channel: channel)
        case .you: YouPage()
        case .appearance: AppearancePage()
        case .server(let server): ServerSettingsPage(server: server)
        }
    }
}

/// A page of settings: Apple's grouped list under Papo's pill, with the call folded into the pill.
struct SettingsPage<Content: View>: View {
    let name: String
    @ViewBuilder let content: Content

    @Environment(LookModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var callReopened = false

    var body: some View {
        List { content }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.papoSidebar)
            .safeAreaBar(edge: .top) {
                TopPill(folded: isCallFolded) { title }
            }
            .toolbarVisibility(.hidden, for: .navigationBar)
    }

    private var isCallFolded: Bool { model.call == .running && !callReopened }

    private var title: some View {
        HStack(spacing: 0) {
            IconButton("chevron-left", "Back") { dismiss() }
            Text(name)
                .font(.headline)
                .lineLimit(1)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isCallFolded {
                CallCapsule { callReopened = true }
                    .transition(.blurReplace)
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, 7)
    }
}
