//! One row of the list as a cell, drawn by SwiftUI. It tells the layout how high the row is, and
//! notices when the row grows by itself, as when a name in it becomes known.

import ChatLayout
import SwiftUI
import UIKit

final class MessageCell: UICollectionViewCell {
    static let reuseIdentifier = "message"

    /// How high the row wants to be; nil once `needsOtherHeight` has looked at it.
    private var wantedHeight: CGFloat?
    /// The height of the row alone, which ends where the cell does.
    private var rowHeight: CGFloat = 0
    private var shapeInsets: () -> EdgeInsets = { EdgeInsets() }

    /// A hosted row adds the part of the bars that it lies under to its own height. The list goes
    /// on behind both bars, so its rows must not hear of them.
    override var safeAreaInsets: UIEdgeInsets { .zero }

    /// `shapeInsets` say where the shape lies in which the row is lifted, when it is. `showsNewLine` puts the
    /// "New messages" line above the row. `resized` is called when the two have another height than
    /// before, also the first time.
    func show(
        _ row: some View, id: some Hashable, shapeInsets: @escaping () -> EdgeInsets,
        showsNewLine: Bool, resized: @escaping () -> Void
    ) {
        wantedHeight = nil
        self.shapeInsets = shapeInsets
        contentConfiguration = UIHostingConfiguration {
            VStack(spacing: 0) {
                if showsNewLine { NewMessagesDivider() }
                row.onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { [weak self] height in
                    self?.rowHeight = height
                }
            }
            // A row that does not fit its cell yet is as high as it needs to be.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height
            } action: { [weak self] height in
                self?.wantedHeight = height
                resized()
            }
            // A cell is used again for other rows: what one of them remembers ends with it.
            .id(id)
        }
        .margins(.all, 0)
        .minSize(width: 0, height: 0)
    }

    /// What iOS lifts off the list while the row is held: the row in the shape of the light that a
    /// jump leaves on it, on the ground that it has there. Nil once the cell is off the screen, from
    /// where nothing can be lifted.
    var lifted: UITargetedPreview? {
        guard window != nil else { return nil }
        let shapeInsets = shapeInsets()
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = UIColor(Color.papoContent)
        parameters.visiblePath = UIBezierPath(
            roundedRect: CGRect(
                x: shapeInsets.leading,
                y: bounds.height - rowHeight + shapeInsets.top,
                width: bounds.width - shapeInsets.leading - shapeInsets.trailing,
                height: rowHeight - shapeInsets.top - shapeInsets.bottom),
            cornerRadius: MessageListRow.cornerRadius)
        return UITargetedPreview(view: contentView, parameters: parameters)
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
