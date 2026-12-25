//! Blocking the person of a profile, or taking it back. What did not go through is said in the profile
//! while that shows, and in the pill at the top after that.

import PapoModel
import SwiftUI

@Observable
final class ProfileBlocking {
    /// What can be tried again.
    private(set) var failed: BlockingStep?

    @ObservationIgnored private var isShown = false

    func appear() { isShown = true }

    func disappear() { isShown = false }

    /// Goes on when the profile closes: the person decided it.
    func perform(
        _ step: BlockingStep, on userId: String, by account: OpenAccount, in model: AppModel
    ) {
        failed = nil
        Task {
            guard let rest = await model.carryOut(step, on: userId, by: account) else { return }
            if isShown {
                failed = rest
            } else {
                model.report(rest, on: userId, by: account)
            }
        }
    }
}
