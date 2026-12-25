//! The first row of the menu that a held message opens: the account's most used reactions, those that
//! are there already marked, and the way to every other emoji. And the same for VoiceOver.

import PapoFFI
import PapoModel
import SwiftUI

extension MessageMenu {
    fileprivate var quickReactions: [QuickReaction] { actions.reactions.quick() }

    fileprivate func isOwn(_ quick: QuickReaction) -> Bool {
        row.reactions.contains { $0.emoji == quick.emoji && $0.isOwn }
    }

    fileprivate func toggle(_ quick: QuickReaction) {
        actions.reactions.toggle(quick.emoji, row)
    }

    fileprivate func chooseReaction() {
        actions.reactions.choose(row)
    }

    /// Nil where the account may not react.
    var palette: UIMenu? {
        guard mayReact else { return nil }
        var reactions = quickReactions.map { quick in
            UIAction(title: quick.name, image: quick.picture, state: isOwn(quick) ? .on : .off) {
                _ in toggle(quick)
            }
        }
        reactions.append(
            UIAction(
                title: String(localized: "More emoji"), image: UIImage(named: "smile-wink-plus")
            ) { _ in chooseReaction() })
        return UIMenu(options: [.displayInline, .displayAsPalette], children: reactions)
    }
}

/// For VoiceOver, whose list of actions shows no mark: the name says what an action does.
struct ReactionSpokenActions: View {
    let menu: MessageMenu

    var body: some View {
        if menu.mayReact {
            ForEach(menu.quickReactions) { quick in
                Button {
                    menu.toggle(quick)
                } label: {
                    Text(
                        verbatim: quick.emoji.nameOfToggling(
                            isOwn: menu.isOwn(quick), for: menu.account))
                }
            }
            Button("More emoji") { menu.chooseReaction() }
        }
    }
}
