//! The question before a message is sent again that may have arrived already.

import SwiftUI

struct UnconfirmedMessage: Identifiable {
    /// The outbox's name for it.
    let id: String
}

extension View {
    /// Asks as soon as there is a message in `question`. On a yes, `send` gets the outbox's name for it.
    func askingToSendTwice(
        _ question: Binding<UnconfirmedMessage?>, send: @escaping (_ localId: String) -> Void
    ) -> some View {
        sheet(item: question) { message in
            Confirmation(
                question: String(localized: "Send it again?"),
                detail: String(
                    localized:
                        "This message may already have arrived. Sending it again could post it twice."
                ),
                action: "Send it again"
            ) { send(message.id) }
        }
    }
}
