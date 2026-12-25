//! Blocking a person from the place that shows them, or taking it back. What did not go through is said
//! there while that place shows, and in the pill at the top after that.

import PapoModel
import SwiftUI

@Observable
final class PersonBlocking {
    /// What can be tried again.
    private(set) var failed: BlockingStep?

    @ObservationIgnored private var isShown = false

    func appear() { isShown = true }

    func disappear() { isShown = false }

    /// Goes on when that place closes: it was decided.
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
