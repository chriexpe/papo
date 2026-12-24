//! A table in a message. Its columns are equally wide, and it scrolls sideways when they need more
//! than the message has.

import PapoModel
import SwiftUI

struct MessageTable: View {
    let header: [MessageText.Cell]
    let rows: [[MessageText.Cell]]
    let style: MessageTextStyle
    @Binding var revealed: Set<Int>

    @ScaledMetric private var columnWidth: CGFloat = 160

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                row(header).fontWeight(.semibold)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, cells in
                    Divider()
                    row(cells)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.papoTile.opacity(0.6))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .padding(.vertical, 2)
    }

    private func row(_ cells: [MessageText.Cell]) -> some View {
        GridRow {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                MessageParagraph(runs: cell.runs, style: style, revealed: $revealed)
                    .font(.subheadline)
                    .multilineTextAlignment(cell.alignment.ofLines)
                    .frame(width: columnWidth - 24, alignment: cell.alignment.ofText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        }
    }
}

extension MessageText.Cell.Alignment {
    fileprivate var ofLines: TextAlignment {
        switch self {
        case .left: .leading
        case .center: .center
        case .right: .trailing
        }
    }

    fileprivate var ofText: Alignment {
        switch self {
        case .left: .leading
        case .center: .center
        case .right: .trailing
        }
    }
}
