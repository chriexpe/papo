//! The menu with what belongs to a conversation and has no button of its own in its title.

import SwiftUI

struct ConversationTools: View {
    /// Nil where it has a button, and for a conversation that is gone, as is `showPins`.
    var showSearch: (() -> Void)?
    let showPins: (() -> Void)?
    let showPeople: () -> Void

    var body: some View {
        MenuButton(
            name: String(localized: "More"), identifier: "more", past: .bottom,
            menu: {
                let search = showSearch.map { action(String(localized: "Search"), "search", $0) }
                let pins = showPins.map {
                    action(String(localized: "Pinned messages"), "pin", $0)
                }
                let people = action(
                    String(localized: "Community members"), "members", showPeople)
                return UIMenu(children: [search, pins, people].compactMap(\.self))
            },
            label: { Image(decorative: "more").frame(width: 44, height: 44) })
    }

    private func action(
        _ name: String, _ icon: String, _ act: @escaping () -> Void
    ) -> UIAction {
        UIAction(title: name, image: UIImage(named: icon), handler: { _ in act() })
    }
}
