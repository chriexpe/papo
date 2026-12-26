//! How high a view is, for what has to stay clear of it.

import SwiftUI

extension View {
    /// Tells the height when the view is laid out first, and whenever that changes.
    func onHeightChange(_ act: @escaping (CGFloat) -> Void) -> some View {
        onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            act(height)
        }
    }
}
