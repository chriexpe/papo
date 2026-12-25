//! What opens when one of the server's emoji is held in a grid: the emoji itself, larger and with its
//! name, and what can be done with it.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerEmojiMenu: ViewModifier {
    let emoji: FfiCustomEmoji
    let account: OpenAccount
    let motion: EmojiMotion

    @Environment(AppModel.self) private var model

    private var isFavorite: Bool {
        account.quickReactions.favorites.contains(.custom(emojiId: emoji.id))
    }

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Group {
                    if isFavorite {
                        Button(action: unchoose) {
                            Label("Remove from favorites", image: "star-filled")
                        }
                    } else {
                        Button(action: choose) {
                            Text("Add to favorites")
                            Text("Favorite emoji stay in your quick reactions.")
                            Image("star")
                        }
                    }
                    Button(action: copyName) { Label("Copy name", image: "copy") }
                }
                .tint(.primary)
            } preview: {
                VStack(spacing: 12) {
                    MovingEmoji(emojiId: emoji.id, side: 96, account: account, motion: motion)
                    Text(verbatim: ":\(emoji.name):").font(.headline)
                }
                .padding(20)
                // What shows here is drawn outside the panel.
                .environment(model)
            }
            .accessibilityActions {
                if isFavorite {
                    Button("Remove from favorites", action: unchoose)
                } else {
                    Button("Add to favorites", action: choose)
                }
                Button("Copy name", action: copyName)
            }
    }

    private func choose() {
        setFavorite(true, told: String(localized: "Added to favorites"))
    }

    private func unchoose() {
        setFavorite(false, told: String(localized: "Removed from favorites"))
    }

    private func copyName() { UIPasteboard.general.string = emoji.name }

    private func setFavorite(_ isFavorite: Bool, told news: String) {
        Task {
            do {
                try await account.session.favoriteSticker(
                    emojiId: emoji.id, name: emoji.name, favorite: isFavorite)
                model.outcomes.confirm(news)
            } catch {
                model.outcomes.report(String(localized: "Couldn’t change the favorite."))
            }
        }
    }
}
