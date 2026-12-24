//! What became of a message that was written here, until the server has it; and, when it did not
//! go, what can be done.

import PapoFFI
import PapoModel
import SwiftUI

struct SendStateLine<Actions: View>: View {
    let state: SendState
    /// Nil when it cannot be sent again.
    let resending: FfiOperation.Resending?
    @ViewBuilder let menu: Actions

    var body: some View {
        if state.needsDecision {
            Menu {
                menu.tint(.primary)
            } label: {
                Text(words).contentShape(.rect.inset(by: -14))
            }
            .font(.caption)
            .foregroundStyle(Color.papoDangerText)
            .accessibilityIdentifier("send-state")
        } else {
            Text(words)
                .font(.caption)
                .foregroundStyle(Color.papoMuted)
                .accessibilityIdentifier("send-state")
        }
    }

    private var words: LocalizedStringKey {
        switch state {
        case .queued: "Queued · saved on this device"
        case .sending: "Sending…"
        case .refused:
            resending == nil
                ? "Not sent · tap to discard" : "Not sent · tap to retry or discard"
        case .unconfirmed: "Delivery unconfirmed · tap to retry"
        }
    }
}

extension SendState {
    /// Whether it waits for the person to do something about it.
    var needsDecision: Bool { self == .refused || self == .unconfirmed }
}
