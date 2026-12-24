//! One row of the list as a cell, drawn by SwiftUI. It tells the layout how high the row is, and
//! notices when the row grows by itself, as when a name in it becomes known.

import ChatLayout
import SwiftUI
import UIKit

final class MessageCell: UICollectionViewCell {
    static let reuseIdentifier = "message"

    /// How high the row wants to be; nil once `needsOtherHeight` has looked at it.
    private var wantedHeight: CGFloat?

    /// A hosted row adds the part of the bars that it lies under to its own height. The list goes
    /// on behind both bars, so its rows must not hear of them.
    override var safeAreaInsets: UIEdgeInsets { .zero }

    /// `resized` is called when the row has another height than before, also the first time.
    func show(_ row: some View, id: some Hashable, resized: @escaping () -> Void) {
        wantedHeight = nil
        contentConfiguration = UIHostingConfiguration {
            row
                // A cell is used again for other rows: what one of them remembers ends with it.
                .id(id)
                // A row that does not fit its cell yet is as high as it needs to be.
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { [weak self] height in
                    self?.wantedHeight = height
                    resized()
                }
        }
        .margins(.all, 0)
        .minSize(width: 0, height: 0)
    }

    /// Whether the row does not fit its cell. True only once for each height, so that a row that is
    /// never satisfied cannot keep the list busy.
    func needsOtherHeight() -> Bool {
        guard let height = wantedHeight else { return false }
        wantedHeight = nil
        return abs(height.rounded(.up) - bounds.height) >= 1
    }

    /// By itself a hosted row is measured without the width that it will get, so its text can come
    /// out too short. ChatLayout looks only at attributes of its own kind.
    override func preferredLayoutAttributesFitting(
        _ attributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        guard let fitting = attributes.copy() as? ChatLayoutAttributes else {
            return super.preferredLayoutAttributesFitting(attributes)
        }
        let width = fitting.layoutFrame.width
        let height = contentView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        fitting.size = CGSize(width: width, height: height.rounded(.up))
        return fitting
    }
}
