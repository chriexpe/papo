//! What a menu and a conversation do about somebody. A failure goes to the pill at the top: the menu
//! that asked is gone by then.

import PapoModel
import SwiftUI

extension AppModel {
    /// Blocks this person at once, or takes it back.
    func setBlocked(_ isBlocked: Bool, _ userId: String, by account: OpenAccount) {
        Task {
            do {
                try await direct.setBlocked(isBlocked, userId, by: account)
            } catch {
                let problem =
                    isBlocked
                    ? String(localized: "Couldn’t block them.")
                    : String(localized: "Couldn’t unblock them.")
                outcomes.report(problem) { self.setBlocked(isBlocked, userId, by: account) }
            }
        }
    }
}
