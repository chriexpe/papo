//! Opening the direct conversation with somebody from inside a panel, which closes once it is there.
//! What went wrong is said in the panel, since the pill that says such things elsewhere lies under it.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class ConversationOpener {
    struct Person: Hashable {
        let account: FfiAccountId
        let userId: String
    }

    /// Whose conversation is on its way.
    private(set) var person: Person?
    private(set) var problem: FeedbackLine?

    @ObservationIgnored private var opening: Task<Void, Never>?

    /// Takes the place of an earlier one that is still on its way.
    func open(
        with userId: String, of account: OpenAccount, in model: AppModel,
        close: @escaping () -> Void
    ) {
        cancel()
        person = Person(account: account.id, userId: userId)
        opening = Task {
            do {
                let channelId = try await model.direct.open(with: userId, from: account.session)
                try Task.checkCancellation()
                close()
                model.navigation.open(
                    .conversation(account: account.id, channelId: channelId), home: .direct)
            } catch {
                // The person went on, or chose somebody else.
                guard !Task.isCancelled else { return }
                problem = Self.line(for: error)
            }
            person = nil
        }
    }

    private static func line(for error: any Error) -> FeedbackLine {
        if case OpeningDirectFailure.refused = error {
            return FeedbackLine(text: "You can’t message them.")
        }
        return FeedbackLine(text: "Couldn’t open the conversation.", action: .tryAgain)
    }

    /// For whoever went on and does not want to land in the conversation any more. Also forgets what
    /// went wrong before.
    func cancel() {
        opening?.cancel()
        person = nil
        problem = nil
    }
}
