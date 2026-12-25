//! What nobody should read over the person's shoulder while they switch apps: iOS keeps a picture of
//! each app for that, taken as it goes away.

import SwiftUI

extension View {
    /// Leaves an empty place while Papo is not the app in use.
    func hiddenInAppSwitcher() -> some View { modifier(HiddenInAppSwitcher()) }
}

private struct HiddenInAppSwitcher: ViewModifier {
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.opacity(phase == .active ? 1 : 0)
    }
}
