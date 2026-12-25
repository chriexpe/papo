//! Changing something about oneself from a page of the settings. What did not go through is said under
//! its row while the page shows, and in the pill at the top after that.

import PapoModel
import SwiftUI

/// The changes that one page asks for.
@Observable
final class ProfileSaving {
    /// What can be tried again.
    private var failed: [ProfileChange.Part: ProfileChange] = [:]

    @ObservationIgnored private var isShown = false

    func appear() { isShown = true }

    func disappear() { isShown = false }

    /// The last change of this part, if it did not go through.
    func failure(of part: ProfileChange.Part) -> ProfileChange? { failed[part] }

    /// For someone who keeps what there is.
    func forgetFailure(of part: ProfileChange.Part) { failed[part] = nil }

    /// Goes on when the page closes: the person decided it.
    func save(_ change: ProfileChange, of account: OpenAccount, in model: AppModel) {
        failed[change.part] = nil
        Task {
            guard await !model.carryOut(change, of: account) else { return }
            if isShown {
                failed[change.part] = change
            } else {
                model.report(change, of: account)
            }
        }
    }
}

extension AppModel {
    /// Whether there is nothing left to be tried again: the server took it, or nobody is signed in
    /// any more to whom it would matter.
    fileprivate func carryOut(_ change: ProfileChange, of account: OpenAccount) async -> Bool {
        do {
            try await account.ownProfile.carryOut(change)
            speak(String(localized: "Saved"))
            return true
        } catch {
            return open[account.id] !== account
        }
    }

    fileprivate func report(_ change: ProfileChange, of account: OpenAccount) {
        outcomes.report(String(localized: change.problem)) { [weak account] in
            // It may have been signed out since, which nothing needs to be said about.
            guard let account else { return }
            Task {
                guard await !self.carryOut(change, of: account) else { return }
                self.report(change, of: account)
            }
        }
    }
}
