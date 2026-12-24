//! The pill at the top of the app that says what became of something whose own place has closed,
//! such as a menu. One at a time, the latest. A problem with a place of its own is told there.

import SwiftUI

@Observable
final class Outcomes {
    struct Outcome: Identifiable {
        let id = UUID()
        /// Already in the person's language.
        let text: String
        /// A problem stays until it is closed. Anything else goes by itself.
        let isProblem: Bool
        var retry: (() -> Void)?
    }

    private(set) var current: Outcome?

    /// Says that something was done which cannot be seen.
    func confirm(_ text: String) {
        current = Outcome(text: text, isProblem: false)
    }

    func report(_ problem: String, retry: (() -> Void)? = nil) {
        current = Outcome(text: problem, isProblem: true, retry: retry)
    }

    /// Does nothing when another one took its place.
    func close(_ outcome: Outcome) {
        if current?.id == outcome.id { current = nil }
    }
}

/// Lies over the top pill of whichever screen shows.
struct OutcomePill: View {
    let outcomes: Outcomes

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
                        announce(outcome)
                        guard !outcome.isProblem else { return }
                        try? await Task.sleep(for: .seconds(2))
                        outcomes.close(outcome)
                    }
            }
        }
        .animation(.smooth(duration: 0.25), value: outcomes.current?.id)
    }

    private func announce(_ outcome: Outcomes.Outcome) {
        var words = AttributedString(outcome.text)
        // The focus returns from the menu or sheet at the same moment, and would cut this off.
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
    }

    private func pill(_ outcome: Outcomes.Outcome) -> some View {
        HStack(spacing: 10) {
            Image(decorative: outcome.isProblem ? "warning" : "check")
                .foregroundStyle(outcome.isProblem ? Color.papoDangerText : .papoMuted)
            Text(verbatim: outcome.text)
                .font(.subheadline.weight(.medium))
                .accessibilityIdentifier("outcome")
            Spacer(minLength: 0)
            if let retry = outcome.retry {
                Button {
                    outcomes.close(outcome)
                    retry()
                } label: {
                    Text("Retry")
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityIdentifier("outcome-retry")
            }
            if outcome.isProblem {
                IconButton("x", "Close") { outcomes.close(outcome) }
                    .accessibilityIdentifier("outcome-close")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, outcome.isProblem ? 4 : 14)
        .padding(.vertical, 4)
        .frame(minHeight: 54)
        // Solid: it lies on the pill's glass, and glass on glass cannot be read.
        .background(Color.papoTile, in: .rect(cornerRadius: 27, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .padding(.horizontal, 12)
    }
}
