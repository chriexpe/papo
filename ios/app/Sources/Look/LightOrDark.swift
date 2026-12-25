//! Whether the app is light or dark: as the iPhone is, or as the theme that the person chose.

import UIKit

enum LightOrDark {
    /// Nil leaves it to the iPhone again.
    ///
    /// Every window follows with all that is presented there, by SwiftUI and by UIKit. SwiftUI's
    /// `preferredColorScheme` leaves out what UIKit presents, such as the question before a link opens.
    static func apply(isDark: Bool?) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            if let isDark {
                scene.traitOverrides.userInterfaceStyle = isDark ? .dark : .light
            } else {
                scene.traitOverrides.remove(UITraitUserInterfaceStyle.self)
            }
        }
    }
}
