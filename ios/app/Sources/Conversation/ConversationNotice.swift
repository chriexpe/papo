//! What stands where the messages would be: they are on their way, there are none, or they cannot
//! be shown.

import PapoFFI
import PapoModel
import SwiftUI

struct ConversationNotice: View {
    let content: ConversationContent
    /// The channel's.
    let name: String
    let retry: () -> Void

    var body: some View {
        switch content {
        case .opening, .messages, .closed(.accountClosed):
            // An account that closes takes the whole page with it a moment later.
            WhenSlow { ProgressView().accessibilityLabel("Loading messages") }
        case .empty:
            Notice(
                "The start of something good.", detail: "Say hello in \(Text(verbatim: name)).")
        case .unreachable:
            Notice("Messages will appear when the server is reachable.")
        case .failed:
            couldNotOpen
        case .closed(let reason):
            if reason.mayPass {
                couldNotOpen
            } else {
                Notice("This channel no longer exists.")
            }
        }
    }

    private var couldNotOpen: some View {
        Notice("Couldn’t open conversation") {
            LinkButton(name: "Retry", action: retry)
                .accessibilityIdentifier("retry-conversation")
        }
    }
}
