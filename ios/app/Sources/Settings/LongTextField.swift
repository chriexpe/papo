//! What the panels have in common in which a text of several lines is written: the ground of the field, and
//! how much of the limit is used.

import PapoModel
import SwiftUI

extension View {
    /// The ground of a field that may grow. The text itself is lower than a finger needs, so a tap beside
    /// it counts too.
    func longTextField(focus: @escaping () -> Void) -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 50)
            .background(Color.papoField, in: .rect(cornerRadius: 24, style: .continuous))
            .contentShape(.rect(cornerRadius: 24, style: .continuous))
            .onTapGesture(perform: focus)
    }
}

struct TextCount: View {
    let count: Int
    let limit: TextLimit

    var body: some View {
        Text(verbatim: "\(count)/\(limit.most)")
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Color.papoMuted)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityLabel("\(count) of \(limit.most) characters")
            .accessibilityIdentifier("text-count")
    }
}
