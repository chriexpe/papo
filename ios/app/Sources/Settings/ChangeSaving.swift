//! Changing something from a page of settings. What did not go through is said under its row while the
//! page shows, and in the pill at the top after that.

import PapoFFI
import PapoModel
import SwiftUI

/// Something that a server can be asked to change.
protocol SavableChange: Sendable {
    associatedtype Part: Hashable, Sendable

    /// What it changes. Two changes of one part would race each other.
    var part: Part { get }
    /// What to say when the server did not take it, or did not answer.
    var problem: LocalizedStringResource { get }
    /// What to say when the server refused it for a reason that stays, so that trying again would not
    /// help. Nil for any other.
    func refusal(_ reason: FfiOperationError) -> LocalizedStringResource?
    /// What VoiceOver says when the server took it.
    var success: String { get }
    /// Whether it is so by now, as far as that can be told. Asked when the server did not answer: it may
    /// have taken the change all the same.
    func isSettled(for account: OpenAccount) -> Bool
    /// What to say when the server took it and signed the account out for it. Nil when it did not.
    func farewell(for account: OpenAccount) -> LocalizedStringResource?

    /// Throws when it did not go through.
    func carryOut(for account: OpenAccount) async throws
}

extension SavableChange {
    func refusal(_ reason: FfiOperationError) -> LocalizedStringResource? { nil }
    var success: String { String(localized: "Saved") }
    func isSettled(for account: OpenAccount) -> Bool { false }
    func farewell(for account: OpenAccount) -> LocalizedStringResource? { nil }
}

/// The changes that one page asks for.
@Observable
final class ChangeSaving<Change: SavableChange> {
    /// What did not go through, until it is tried again or something else is asked for.
    private var failed: [Change.Part: FailedChange<Change>] = [:]

    @ObservationIgnored private var isShown = false

    func appear() { isShown = true }

    func disappear() { isShown = false }

    /// The last change of this part, if it did not go through.
    func failure(of part: Change.Part) -> FailedChange<Change>? { failed[part] }

    /// For someone who keeps what there is.
    func forgetFailure(of part: Change.Part) { failed[part] = nil }

    /// Goes on when the page closes: the person decided it.
    func save(_ change: Change, of account: OpenAccount, in model: AppModel) {
        failed[change.part] = nil
        // An earlier page may have left it there.
        model.outcomes.withdraw(about: ChangedPart(account: account.id, part: change.part))
        // Immediately: what shows before the server answers has to show in the same moment, or a row that
        // was dropped would go back first.
        Task.immediate {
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
struct FailedChange<Change: SavableChange> {
    let change: Change
    let problem: LocalizedStringResource
    /// Whether it can go through another time. A picture that the SDK refuses never does.
    let mayTryAgain: Bool
    /// The server was asked and did not say whether it took the change.
    private let isUnanswered: Bool

    init(_ change: Change, _ reason: any Error) {
        self.change = change
        isUnanswered = if case FfiOperationError.Unknown = reason { true } else { false }
        if case FfiOperationError.Image(let refusal) = reason {
            problem = refusal == .TooLarge ? "This picture is too large." : change.problem
            mayTryAgain = false
        } else if let refusal = (reason as? FfiOperationError).flatMap(change.refusal) {
            problem = refusal
            mayTryAgain = false
        } else {
            problem = change.problem
            mayTryAgain = true
        }
    }

    /// Whether the server turns out to have taken it. A refusal is one, whatever is so by now.
    func isSettled(for account: OpenAccount) -> Bool {
        isUnanswered && change.isSettled(for: account)
    }
}

/// What the pill at the top can be about.
private struct ChangedPart<Part: Hashable & Sendable>: Hashable {
    let account: FfiAccountId
    let part: Part
}

extension AppModel {
    /// Nil when there is nothing left to be said: the server took it, or nobody is signed in any more
    /// to whom it would matter.
    fileprivate func carryOut<Change: SavableChange>(
        _ change: Change, of account: OpenAccount
    ) async -> FailedChange<Change>? {
        do {
            try await change.carryOut(for: account)
        } catch {
            guard open[account.id] === account else { return nil }
            let failure = FailedChange(change, error)
            guard failure.isSettled(for: account) else { return failure }
        }
        speak(change.success)
        if let farewell = change.farewell(for: account) {
            // Chats asks for the sign-in.
            navigation.close(pagesOf: account.id)
            outcomes.confirm(String(localized: farewell), untilClosed: true)
        }
        return nil
    }

    fileprivate func report<Change: SavableChange>(
        _ failure: FailedChange<Change>, of account: OpenAccount
    ) {
        let problem = String(localized: failure.problem)
        let subject = ChangedPart(account: account.id, part: failure.change.part)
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
