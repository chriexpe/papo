//! How far up `TalkButton` has to be so that it lies over no button of the page under it. A page with
//! something down there says how high that is.

import SwiftUI

@Observable
final class TalkButtonPlace {
    /// For each page that shows, in points from the lower end of the safe area. Two show while one takes
    /// the place of the other.
    fileprivate var heights: [UUID: CGFloat] = [:]

    var clearance: CGFloat { heights.values.max() ?? 0 }
}

extension View {
    /// Goes on a page whose lowest `height` points are not to be covered.
    func talkButtonClears(_ height: CGFloat) -> some View {
        modifier(TalkButtonClearance(height: height))
    }
}

private struct TalkButtonClearance: ViewModifier {
    let height: CGFloat

    @Environment(AppModel.self) private var model
    @State private var id = UUID()
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                isShown = true
                model.talkButton.heights[id] = height
            }
            .onDisappear {
                isShown = false
                model.talkButton.heights[id] = nil
            }
            .onChange(of: height) { if isShown { model.talkButton.heights[id] = height } }
    }
}
