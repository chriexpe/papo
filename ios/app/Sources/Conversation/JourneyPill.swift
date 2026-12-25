//! What a jump says while the messages it leads to are on their way. The ones on screen stay.

import PapoModel
import SwiftUI

struct JourneyPill: View {
    let journey: ConversationVisit.Journey
    let cancel: () -> Void

    var body: some View {
        // Most of them are on this device, and there at once.
        WhenSlow {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(words).font(.subheadline)
                Spacer(minLength: 0)
                LinkButton(name: "Cancel", action: cancel)
                    .accessibilityIdentifier("cancel-journey")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 12)
        }
    }

    private var words: LocalizedStringKey {
        switch journey {
        case .new: "Loading messages"
        case .original: "Opening original message…"
        case .pinned: "Opening pinned message…"
        case .oldestSkipped: "Loading earlier unread messages…"
        }
    }
}
