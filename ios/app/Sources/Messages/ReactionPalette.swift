//! The first row of a message's menu: the account's most used reactions, those that are there already
//! marked. For SwiftUI's menus, for the one that UIKit opens on a hold, and for VoiceOver.

import PapoFFI
import PapoModel
import SwiftUI

extension MessageMenu {
    /// Empty where the account may not react.
    fileprivate var quickReactions: [QuickReaction] { mayReact ? actions.reactions.quick() : [] }

    fileprivate func isOwn(_ quick: QuickReaction) -> Bool {
        row.reactions.contains { $0.emoji == quick.emoji && $0.isOwn }
    }

    fileprivate func toggle(_ quick: QuickReaction) {
        actions.reactions.toggle(quick.emoji, row)
    }

    /// Nil when there is nothing to choose from.
    var palette: UIMenu? {
        let reactions = quickReactions
        guard !reactions.isEmpty else { return nil }
        return UIMenu(
            options: [.displayInline, .displayAsPalette],
            children: reactions.map { quick in
                UIAction(
                    title: quick.name, image: quick.picture, state: isOwn(quick) ? .on : .off
                ) { _ in toggle(quick) }
            })
    }
}

/// For SwiftUI's menus.
struct ReactionPalette: View {
    let menu: MessageMenu

    var body: some View {
        let reactions = menu.quickReactions
        if !reactions.isEmpty {
            ControlGroup {
                ForEach(reactions) { quick in
                    Toggle(
                        isOn: Binding {
                            menu.isOwn(quick)
                        } set: { _ in
                            menu.toggle(quick)
                        }
                    ) {
                        Label {
                            Text(verbatim: quick.name)
                        } icon: {
                            Image(uiImage: quick.picture)
                        }
                    }
                }
            }
            .controlGroupStyle(.palette)
            // A palette would stay open, as for choosing several.
            .menuActionDismissBehavior(.enabled)
        }
    }
}

/// For VoiceOver, whose list of actions shows no mark: the name says what an action does.
struct ReactionSpokenActions: View {
    let menu: MessageMenu

    var body: some View {
        ForEach(menu.quickReactions) { quick in
            Button {
                menu.toggle(quick)
            } label: {
                Text(
                    verbatim: quick.emoji.nameOfToggling(
                        isOwn: menu.isOwn(quick), for: menu.account))
            }
        }
    }
}
