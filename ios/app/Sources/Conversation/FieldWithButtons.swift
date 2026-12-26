//! Where the buttons in the field are: beside its text, or under it.

import SwiftUI

/// The field with the buttons at its end. Two buttons leave little room for words, so they go under a
/// text of more than one line, which then has the whole width. The field stays the same view in both
/// places, or the keyboard would go.
struct FieldWithButtons: Layout {
    /// Whether they go under a longer text at all.
    let makesRoom: Bool
    /// The text has a line break of its own.
    let breaksLine: Bool

    /// Wider than any line that somebody writes.
    private static let endless: CGFloat = 100_000

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let (field, buttons) = (subviews[0], subviews[1].sizeThatFits(.unspecified))
        // The stack around it also asks how narrow and how wide it could be.
        guard let width = proposal.width, width.isFinite, width > buttons.width else {
            let height = max(field.sizeThatFits(proposal).height, buttons.height)
            return CGSize(width: max(proposal.width ?? 0, buttons.width), height: height)
        }
        if isUnder(field, buttons, width) {
            return CGSize(width: width, height: height(of: field, width) + buttons.height)
        }
        return CGSize(
            width: width, height: max(height(of: field, width - buttons.width), buttons.height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let (field, buttons) = (subviews[0], subviews[1].sizeThatFits(.unspecified))
        let isUnder = isUnder(field, buttons, bounds.width)
        let width = max(0, bounds.width - (isUnder ? 0 : buttons.width))
        let height = bounds.height - (isUnder ? buttons.height : 0)
        field.place(
            at: bounds.origin, proposal: ProposedViewSize(width: width, height: height))
        subviews[1].place(
            at: CGPoint(x: bounds.maxX, y: bounds.maxY), anchor: .bottomTrailing,
            proposal: .unspecified)
    }

    /// Judged by the room beside the buttons in both places, or it would go back and forth.
    private func isUnder(_ field: LayoutSubview, _ buttons: CGSize, _ width: CGFloat) -> Bool {
        guard makesRoom, width > buttons.width else { return false }
        return breaksLine
            || height(of: field, width - buttons.width) > height(of: field, Self.endless)
    }

    private func height(of field: LayoutSubview, _ width: CGFloat) -> CGFloat {
        field.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }
}
