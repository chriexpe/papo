//! What stands where the messages would be: they are on their way, there are none, or they cannot
//! be shown.

import PapoFFI
import PapoModel
import SwiftUI

struct ConversationNotice: View {
    let content: ConversationContent
    let subject: ConversationSubject?
    let retry: () -> Void

    var body: some View {
        switch content {
        case .opening, .messages, .closed(.accountClosed):
            // An account that closes takes the whole page with it a moment later.
            WhenSlow { ProgressView().accessibilityLabel("Loading messages") }
        case .empty:
            Notice("The start of something good.", detail: greeting)
        case .unreachable:
            Notice("Messages will appear when the server is reachable.")
        case .failed:
            couldNotOpen
        case .closed(let reason):
            if reason.mayPass {
                couldNotOpen
            } else if case .person = subject {
                Notice("This conversation is no longer available.")
            } else {
                Notice("This channel no longer exists.")
            }
        }
    }

    private var greeting: LocalizedStringKey {
        let name = subject?.name ?? ""
        return if case .person = subject {
            "Say hello to \(Text(verbatim: name))."
        } else {
            "Say hello in \(Text(verbatim: name))."
        }
    }

    private var couldNotOpen: some View {
        Notice("Couldn’t open conversation") {
            LinkButton(name: "Retry", action: retry)
                .accessibilityIdentifier("retry-conversation")
        }
    }
}
