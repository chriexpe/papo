//! What a jump says while the messages it leads to are on their way, and when they do not come. The
//! ones on screen stay.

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
        case .found: "Opening message…"
        case .oldestSkipped: "Loading earlier unread messages…"
        }
    }
}

extension ConversationVisit.Journey {
    /// What to say when it did not work.
    var problem: String {
        switch self {
        case .original: String(localized: "Couldn’t open original message")
        case .pinned: String(localized: "Couldn’t open the pinned message")
        case .found: String(localized: "Couldn’t open the message")
        case .new, .oldestSkipped: String(localized: "Couldn’t load these messages")
        }
    }
}
