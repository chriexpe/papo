//! Closing a direct conversation, and blocking somebody and taking it back, from wherever that is
//! offered. A failure goes to the pill at the top: the menu that asked is gone by then.

import PapoFFI
import PapoModel
import SwiftUI

/// What can be done about somebody, and tried again when it did not go through.
enum BlockingStep {
    case block, unblock
    /// Brings back the conversation, which the server keeps hidden after an unblock.
    case reopen

    var problem: LocalizedStringResource {
        switch self {
        case .block: "Couldn’t block them."
        case .unblock: "Couldn’t unblock them."
        case .reopen: "Couldn’t open the conversation."
        }
    }
}

extension AppModel {
    /// At once: writing to them brings it back.
    func close(_ conversation: FfiDirectMessageItem) {
        guard let account = open[conversation.account] else { return }
        Task {
            do {
                try await direct.close(conversation, of: account.session)
            } catch {
                outcomes.report(String(localized: "Couldn’t close the conversation.")) {
                    self.close(conversation)
                }
            }
        }
    }

    func perform(_ step: BlockingStep, on userId: String, by account: OpenAccount) {
        Task {
            if let rest = await carryOut(step, on: userId, by: account) {
                report(rest, on: userId, by: account)
            }
        }
    }

    /// Gives what is left to be tried again, or nil when all of it went through.
    func carryOut(
        _ step: BlockingStep, on userId: String, by account: OpenAccount
    ) async -> BlockingStep? {
        do {
            switch step {
            case .block: try await direct.setBlocked(true, userId, by: account)
            case .unblock: try await direct.setBlocked(false, userId, by: account)
            case .reopen: _ = try await direct.open(with: userId, from: account.session)
            }
            return nil
        } catch OpeningDirectFailure.refused {
            // They block this account too, and another try would change nothing.
            return nil
        } catch OpeningDirectFailure.failed {
            return .reopen
        } catch {
            return step
        }
    }

    func report(_ step: BlockingStep, on userId: String, by account: OpenAccount) {
        outcomes.report(String(localized: step.problem)) { [id = account.id] in
            // It may have been signed out since, and in again with a session of its own.
            guard let account = self.open[id] else { return }
            self.perform(step, on: userId, by: account)
        }
    }
}
