//! Which pictures of the call a view needs from the server: some while it is on the screen, and none while
//! another page covers it or the app is in the background.

import PapoFFI
import PapoModel
import SwiftUI

extension View {
    func needsCallPictures(_ tiles: [FfiTileKey]) -> some View {
        modifier(NeedsCallPictures(tiles: tiles))
    }
}

private struct NeedsCallPictures: ViewModifier {
    let tiles: [FfiTileKey]

    /// Tells this view from every other that needs the same picture.
    private final class Viewer {}

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var viewer = Viewer()
    /// A covered page keeps its state and only disappears.
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onAppear { isShown = true }
            .onDisappear {
                isShown = false
                model.call.videos.show([], in: viewer)
            }
            .onChange(of: isShown && phase != .background ? tiles : []) { _, tiles in
                model.call.videos.show(tiles, in: viewer)
            }
    }
}
