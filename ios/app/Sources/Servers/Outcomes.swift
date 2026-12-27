//! The pill at the top of the app that says what became of something whose own place has closed,
//! such as a menu. One at a time, the latest. A problem with a place of its own is told there.

import SwiftUI

@Observable
final class Outcomes {
    struct Outcome: Identifiable {
        let id = UUID()
        /// Already in the person's language.
        let text: String
        let isProblem: Bool
        /// How long it stays. Nil until it is closed.
        var stay: Duration?
        var remedy: Remedy?
        /// What it says something of, where a newer change can make it out of date.
        var subject: AnyHashable?

        var canBeClosed: Bool { isProblem || stay == nil }
    }

    /// What the person can do about a problem.
    enum Remedy {
        case retry(() -> Void)
        case openSettings
    }

    private(set) var current: Outcome?

    /// Says that something was done which cannot be seen, or what else came of it.
    func confirm(_ text: String, untilClosed: Bool = false) {
        tell(Outcome(text: text, isProblem: false, stay: untilClosed ? nil : .seconds(2)))
    }

    /// Says what is wrong with something that goes on all the same. A problem that the person can do
    /// something about comes first.
    func mention(_ problem: String) {
        if case .some = current?.remedy { return }
        tell(Outcome(text: problem, isProblem: true, stay: .seconds(4)))
    }

    /// Stays until it is closed.
    func report(
        _ problem: String, about subject: AnyHashable? = nil, retry: (() -> Void)? = nil
    ) {
        tell(
            Outcome(
                text: problem, isProblem: true, remedy: retry.map(Remedy.retry), subject: subject))
    }

    /// Takes back what was said about this. Someone who asks for something newer no longer wants the
    /// earlier one tried again.
    func withdraw(about subject: AnyHashable) {
        if current?.subject == subject { current = nil }
    }

    /// Carries out what something that closes asked for, and says `problem` when it fails.
    func attempt(orReport problem: String, _ change: @escaping () async throws -> Void) {
        Task {
            do {
                try await change()
            } catch {
                report(problem)
            }
        }
    }

    /// For what iOS keeps from the app until the person allows it in the Settings.
    func reportRefusal(_ problem: String) {
        tell(Outcome(text: problem, isProblem: true, remedy: .openSettings))
    }

    /// VoiceOver says it here and not in the pill, of which there are two while the viewer is open.
    private func tell(_ outcome: Outcome) {
        current = outcome
        speak(outcome.text)
    }

    /// Does nothing when another one took its place.
    func close(_ outcome: Outcome) {
        if current?.id == outcome.id { current = nil }
    }
}

/// Lies over the top pill of whichever screen shows.
struct OutcomePill: View {
    let outcomes: Outcomes

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let motion: AnyTransition =
            reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
        ZStack(alignment: .top) {
            if let outcome = outcomes.current {
                pill(outcome)
                    .id(outcome.id)
                    .transition(motion)
                    // Again for one that takes the place of another.
                    .task(id: outcome.id) {
                        guard let stay = outcome.stay else { return }
                        try? await Task.sleep(for: stay)
                        outcomes.close(outcome)
                    }
            }
        }
        .animation(.smooth(duration: 0.25), value: outcomes.current?.id)
    }

    private func pill(_ outcome: Outcomes.Outcome) -> some View {
        HStack(spacing: 10) {
            Image(decorative: outcome.isProblem ? "warning" : "check")
                .foregroundStyle(outcome.isProblem ? Color.papoDangerText : .papoMuted)
            Text(verbatim: outcome.text)
                .font(.subheadline.weight(.medium))
                .accessibilityIdentifier("outcome")
            Spacer(minLength: 0)
            switch outcome.remedy {
            case .retry(let retry):
                remedy("Retry", outcome, action: retry)
                    .accessibilityIdentifier("outcome-retry")
            case .openSettings:
                remedy("Open Settings", outcome) { openURL.openSettings() }
                    .accessibilityIdentifier("outcome-settings")
            case nil:
                EmptyView()
            }
            if outcome.canBeClosed {
                IconButton("x", "Close") { outcomes.close(outcome) }
                    .accessibilityIdentifier("outcome-close")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, outcome.canBeClosed ? 4 : 14)
        .padding(.vertical, 4)
        .frame(minHeight: 54)
        // Solid: it lies on the pill's glass, and glass on glass cannot be read.
        .background(Color.papoTile, in: .rect(cornerRadius: 27, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .padding(.horizontal, 12)
    }

    private func remedy(
        _ words: LocalizedStringKey, _ outcome: Outcomes.Outcome, action: @escaping () -> Void
    ) -> some View {
        Button {
            outcomes.close(outcome)
            action()
        } label: {
            Text(words)
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
    }
}
