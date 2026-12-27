//! The pictures of the call that runs, one for each camera and each screen that somebody shows, for all
//! the places that show them. The own screen has none. Which of them the server sends is `CallVideos`'s.

import PapoFFI
import PapoModel
import PapoNative
import SwiftUI

@Observable
final class CallPictures {
    /// How many the server sends at once.
    static let received = Int(papo_ios_received_pictures())

    private var pictures: [FfiTileKey: CallPicture] = [:]
    @ObservationIgnored private var attempt: Attempt?

    subscript(tile: FfiTileKey) -> CallPicture? { pictures[tile] }

    /// Width by height of those that arrived.
    var shapes: [FfiTileKey: Double] {
        pictures.compactMapValues { picture in
            picture.size.map { Double($0.width / max($0.height, 1)) }
        }
    }

    /// Keeps one for each of `tiles`, and closes the others and those of another call.
    fileprivate func keep(
        _ tiles: [FfiTileKey], of own: String?, in call: FfiCall?, attempt: Attempt?
    ) {
        let isSameCall = attempt == self.attempt
        self.attempt = attempt
        for (tile, picture) in pictures where !isSameCall || !tiles.contains(tile) {
            picture.close()
            pictures[tile] = nil
        }
        guard let call, attempt != nil else { return }
        for tile in tiles where pictures[tile] == nil {
            pictures[tile] = CallPicture(of: tile, isOwn: tile.userId == own, in: call)
        }
    }
}

extension View {
    /// For the one view that every screen is in.
    func keepsCallPictures() -> some View { modifier(KeepsCallPictures()) }
}

private struct KeepsCallPictures: ViewModifier {
    @Environment(AppModel.self) private var model

    private struct Shown: Equatable {
        let attempt: Attempt?
        let tiles: [FfiTileKey]
    }

    func body(content: Content) -> some View {
        let videos = model.call.videos
        content.onChange(of: Shown(attempt: videos.attempt, tiles: videos.tiles)) { _, shown in
            let you = model.call.people.people.first(where: \.isYou)
            model.callPictures.keep(
                shown.tiles.filter { you?.isOwnScreen($0) != true }, of: you?.userId,
                in: model.client.activeCall(), attempt: shown.attempt)
        }
    }
}
