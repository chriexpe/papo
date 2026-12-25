//! Under a message whose edit or deletion failed: that it did, and what can be done then. Until one
//! of the two is chosen, what is sent afterwards does not go.

import SwiftUI

struct ChangeFailedLine: View {
    let problem: LocalizedStringKey
    let tryAgain: () -> Void
    /// What the button is called that leaves the message as the server has it.
    let dismissal: LocalizedStringKey
    let dismiss: () -> Void

    var body: some View {
        // Beside each other only where the words of the language and the text size leave room.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { parts }
            VStack(alignment: .leading, spacing: 0) { parts }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("change-failed")
    }

    @ViewBuilder private var parts: some View {
        Text(problem)
            .font(.caption)
            .foregroundStyle(Color.papoDangerText)
        HStack(spacing: 12) {
            LinkButton(name: "Try again", action: tryAgain)
            LinkButton(name: dismissal, action: dismiss)
        }
    }
}
