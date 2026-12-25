//! The upper edge of a list that goes on under what stands above it, such as a field to search in.
//! iOS would cut its rows off there.

import SwiftUI

extension View {
    /// Lets the uppermost `height` points fade out. Below, the list goes on up to the edge of the
    /// screen, or of the keyboard.
    func fadingTop(height: CGFloat) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: height)
                Color.black
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}
