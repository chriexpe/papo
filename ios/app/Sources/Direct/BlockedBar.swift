//! Stands where the text field was, in a direct conversation in which one of the two blocks the other.

import PapoModel
import SwiftUI

struct BlockedBar: View {
    let barrier: DirectStanding.Barrier
    /// Whom the conversation is with.
    let person: String
    let name: String
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            words
                .font(.subheadline)
                .padding(.vertical, 13)
                .accessibilityIdentifier("blocked")
            Spacer(minLength: 0)
            if barrier == .youBlocked { unblock }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var words: Text {
        switch barrier {
        case .youBlocked: Text("You blocked \(name).")
        // Never who blocks whom.
        case .refused: Text("You can’t message \(name).")
        }
    }

    @ViewBuilder private var unblock: some View {
        if account.blocks.isChanging(person) {
            ProgressView().frame(width: 44, height: 44)
        } else {
            LinkButton(name: "Unblock") { model.perform(.unblock, on: person, by: account) }
                .accessibilityLabel("Unblock \(name)")
                .accessibilityIdentifier("unblock")
        }
    }
}
