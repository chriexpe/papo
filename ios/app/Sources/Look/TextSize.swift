//! The size of Papo's text: the iPhone's own, made larger or smaller by the steps that the person chose.

import UIKit

enum TextSize {
    /// From the smallest to the largest, as iOS has them.
    private static let all: [UIContentSizeCategory] = [
        .extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge,
        .extraExtraExtraLarge, .accessibilityMedium, .accessibilityLarge,
        .accessibilityExtraLarge, .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
    ]

    /// Every window and sheet follows, UIKit's views and SwiftUI's alike. Zero steps leave the size to
    /// the iPhone again.
    static func apply(steps: Int) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            guard steps != 0, let size = size(steps: steps) else {
                scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
                continue
            }
            scene.traitOverrides.preferredContentSizeCategory = size
        }
    }

    /// Nil when iOS has a size that is not known here.
    private static func size(steps: Int) -> UIContentSizeCategory? {
        // The application's own is the iPhone's, which no override changes.
        guard let own = all.firstIndex(of: UIApplication.shared.preferredContentSizeCategory) else {
            return nil
        }
        return all[min(max(own + steps, 0), all.count - 1)]
    }
}
