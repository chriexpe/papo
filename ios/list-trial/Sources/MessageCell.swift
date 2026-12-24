//! One message as a cell of the list, drawn by SwiftUI, and the height that the layout is told.

import ChatLayout
import SwiftUI
import UIKit

final class MessageCell: UICollectionViewCell {
    static let reuseIdentifier = "message"

    private(set) var number: Int?

    /// A hosted row adds the part of the bars that it lies under to its own height. The list goes
    /// on behind both bars, so its rows must not hear of them.
    override var safeAreaInsets: UIEdgeInsets { .zero }

    func show(_ message: Message) {
        number = message.number
        contentConfiguration = UIHostingConfiguration {
            MessageRow(message: message)
                // A cell is used again for other messages: what one row remembers ends with it.
                .id(message.number)
        }
        .margins(.all, 0)
        .minSize(width: 0, height: 0)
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
        fitting.size = CGSize(width: width, height: height(atWidth: width))
        return fitting
    }

    private func height(atWidth width: CGFloat) -> CGFloat {
        contentView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height.rounded(.up)
    }

    /// The height of a message in a cell of its own, away from the list and its bars: what its row
    /// in the list has to have as well.
    static func height(of message: Message, atWidth width: CGFloat) -> CGFloat {
        let cell = MessageCell(frame: CGRect(x: 0, y: 0, width: width, height: 100))
        cell.show(message)
        return cell.height(atWidth: width)
    }
}

extension Message {
    /// A guess from the length of the text, for a row that has not been on the screen. The real
    /// list can do no better, so the trial must not know the true height either.
    var roughHeight: CGFloat {
        let lines = (CGFloat(text.count) / 38).rounded(.up)
        return 36 + lines * 21 + (hasPicture ? 208 : 0)
    }
}

private struct MessageRow: View {
    let message: Message

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle().fill(.secondary).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 8) {
                // The UI test finds a message by this. `verbatim`, or it would read #9,998.
                Text(verbatim: "#\(message.number)").font(.caption)
                Text(verbatim: message.text)
                if message.hasPicture {
                    LinearGradient(
                        colors: [.yellow, .orange, .blue], startPoint: .top, endPoint: .bottom
                    )
                    .frame(width: 280, height: 200)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))
                }
                if message.hasCard {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.blue)
                        .frame(width: 280, height: 96)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
