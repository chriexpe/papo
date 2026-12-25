//! What a person does about messages that did not go, and about changes that did not. The question
//! before a message is sent twice is `SendingTwice`'s.

import PapoFFI
import PapoModel

/// Every message goes by the outbox's name for it.
struct UnsentMessages {
    let account: OpenAccount
    let outcomes: Outcomes

    func sendAgain(_ localId: String, accepting: FfiOperation.Resending) {
        outcomes.attempt(orReport: String(localized: "Could not queue message")) {
            try await account.session.sendAgain(localId: localId, accepting: accepting)
        }
    }

    func discard(_ localId: String) {
        outcomes.attempt(orReport: String(localized: "Something went wrong.")) {
            try await account.session.discardUnsent(localId: localId)
        }
    }

    func changeAgain(_ localId: String) {
        outcomes.attempt(orReport: String(localized: "Something went wrong.")) {
            try await account.session.changeAgain(localId: localId)
        }
    }
}
