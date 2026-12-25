//! What a whole screen stands on.

import SwiftUI

enum ScreenGround: View {
    /// Of the screens that list conversations or settings. With more than one background colour it is a
    /// gradient of them.
    case sidebar
    /// Of a conversation.
    case content

    var body: some View {
        switch self {
        case .sidebar:
            LinearGradient(
                colors: Look.drawn.colours.sidebar, startPoint: .top, endPoint: .bottom)
        case .content:
            Color.papoContent
        }
    }
}

extension View {
    /// The ground goes on behind the keyboard, whose round corners show it.
    func screenGround(_ ground: ScreenGround) -> some View {
        background { ground.ignoresSafeArea() }
    }
}
