//! The star on a corner of a GIF, which makes it one of the account's favorites or takes it out again.
//! What becomes of the GIF then is `FavoriteGifs`' to say.

import PapoModel
import SwiftUI

struct GifStar: View {
    let gif: KeepableGif
    /// Of the picture under it, which keeps at least half of each side for its own tap.
    let room: CGSize
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    private static let target: CGFloat = 44

    var body: some View {
        ZStack {
            // Until it is known, a tap could do the opposite of what the person meant.
            if let isFavorite = account.favoriteGifs.contains(gif) { button(isFavorite) }
        }
        .task(id: gif) { await account.favoriteGifs.lookUp(gif) }
    }

    private func button(_ isFavorite: Bool) -> some View {
        Button {
            change(to: !isFavorite)
        } label: {
            Image(isFavorite ? "star-filled" : "star")
                .resizable()
                .frame(width: 14, height: 14)
                .foregroundStyle(isFavorite ? Color.papoLink : .white)
                .frame(width: 24, height: 24)
                .background(.black.opacity(0.6), in: .circle)
                // On that ground the colour of the light look is hard to see.
                .environment(\.colorScheme, .dark)
                .padding(6)
                .frame(
                    width: min(Self.target, room.width / 2),
                    height: min(Self.target, room.height / 2), alignment: .topTrailing
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")
        .accessibilityIdentifier("gif-star")
    }

    private func change(to isFavorite: Bool) {
        // The star shows it at once, and nothing else has to.
        speak(
            isFavorite
                ? String(localized: "Added to favorites")
                : String(localized: "Removed from favorites"))
        Task {
            do throws(FavoriteGifs.Failure) {
                try await account.favoriteGifs.set(gif, isFavorite: isFavorite)
            } catch {
                model.outcomes.report(error.words)
            }
        }
    }
}

extension FavoriteGifs.Failure {
    fileprivate var words: String {
        switch self {
        case .full: String(localized: "Your favorites are full. Remove one to add another.")
        case .notKeepable: String(localized: "This GIF can’t be kept as a favorite.")
        case .notAdded: String(localized: "Couldn’t save this GIF.")
        case .notRemoved: String(localized: "Couldn’t change the favorite.")
        }
    }
}
