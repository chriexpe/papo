//! The work of a page that goes on while something fills the whole screen, such as a video, a file or
//! the camera. UIKit takes the app's pages out of the window for that, SwiftUI calls it a
//! disappearance and ends their tasks, and the conversation would be another one afterwards.

import PapoModel
import SwiftUI

extension View {
    /// As `task`, but it ends only once the page is left: for another one over it, another place, or
    /// for good.
    func pageTask(_ work: @escaping @MainActor () async -> Void) -> some View {
        pageTask(id: true, work)
    }

    /// As `task(id:)`, with the same difference.
    func pageTask(
        id: some Equatable, _ work: @escaping @MainActor () async -> Void
    ) -> some View {
        modifier(PageTask(id: id, work: work))
    }
}

private struct PageTask<ID: Equatable>: ViewModifier {
    let id: ID
    let work: @MainActor () async -> Void

    @Environment(AppModel.self) private var model
    @State private var stay = PageStay()
    /// Where the page is, which is where the person was when it first showed.
    @State private var position: Navigation.Position?

    func body(content: Content) -> some View {
        content
            .onAppear {
                position = position ?? model.navigation.position
                stay.begin(work)
            }
            .onChange(of: id) { stay.change(to: work) }
            .onDisappear {
                stay.hide { [navigation = model.navigation, position] in
                    navigation.position == position
                }
            }
    }
}
