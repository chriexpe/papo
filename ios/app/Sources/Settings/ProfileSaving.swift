//! Changing something about oneself from a page of the settings. What did not go through is said under
//! its row while the page shows, and in the pill at the top after that.

import PapoFFI
import PapoModel
import SwiftUI

/// The changes that one page asks for.
@Observable
final class ProfileSaving {
    /// What did not go through, until it is tried again or something else is asked for.
    private var failed: [ProfileChange.Part: FailedChange] = [:]

    @ObservationIgnored private var isShown = false

    func appear() { isShown = true }

    func disappear() { isShown = false }

    /// The last change of this part, if it did not go through.
    func failure(of part: ProfileChange.Part) -> FailedChange? { failed[part] }

    /// For someone who keeps what there is.
    func forgetFailure(of part: ProfileChange.Part) { failed[part] = nil }

    /// Goes on when the page closes: the person decided it.
    func save(_ change: ProfileChange, of account: OpenAccount, in model: AppModel) {
        failed[change.part] = nil
        // An earlier page may have left it there.
        model.outcomes.withdraw(about: OwnPart(account: account.id, part: change.part))
        Task {
            guard let failure = await model.carryOut(change, of: account) else { return }
            if isShown {
                failed[change.part] = failure
            } else {
                model.report(failure, of: account)
            }
        }
    }
}

/// A change that the server did not take, or that never got to it.
struct FailedChange {
    let change: ProfileChange
    let problem: LocalizedStringResource
    /// Whether it can go through another time. A picture that the SDK refuses never does.
    let mayTryAgain: Bool

    init(_ change: ProfileChange, _ reason: any Error) {
        self.change = change
        if case FfiOperationError.Image(let refusal) = reason {
            problem = refusal == .TooLarge ? "This picture is too large." : change.problem
            mayTryAgain = false
        } else {
            problem = change.problem
            mayTryAgain = true
        }
    }
}

/// What the pill at the top can be about.
private struct OwnPart: Hashable {
    let account: FfiAccountId
    let part: ProfileChange.Part
}

extension AppModel {
    /// Nil when there is nothing left to be said: the server took it, or nobody is signed in any more
    /// to whom it would matter.
    fileprivate func carryOut(
        _ change: ProfileChange, of account: OpenAccount
    ) async -> FailedChange? {
        do {
            try await account.ownProfile.carryOut(change)
            speak(String(localized: "Saved"))
            return nil
        } catch {
            return open[account.id] === account ? FailedChange(change, error) : nil
        }
    }

    fileprivate func report(_ failure: FailedChange, of account: OpenAccount) {
        let problem = String(localized: failure.problem)
        let subject = OwnPart(account: account.id, part: failure.change.part)
        guard failure.mayTryAgain else { return outcomes.report(problem, about: subject) }
        outcomes.report(problem, about: subject) { [weak account] in
            // It may have been signed out since, which nothing needs to be said about.
            guard let account else { return }
            Task {
                guard let failure = await self.carryOut(failure.change, of: account) else { return }
                self.report(failure, of: account)
            }
        }
    }
}
