//! What the composer says under the field: why the last message did not go, and what to do with one
//! that is held because something else is written there now.

import PapoModel
import SwiftUI

struct ComposerNotes: View {
    let composer: Composer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let problem = composer.problem {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(decorative: "warning").imageScale(.small)
                    Text(verbatim: problem.words).accessibilityIdentifier("composer-problem")
                }
                .font(.subheadline)
                .foregroundStyle(Color.papoDangerText)
                .padding(.leading, 18)
                .padding(.trailing, 14)
                .padding(.bottom, 8)
            }
            if composer.heldCount > 0 { held }
        }
        // It stands beside the field, where the focus stays.
        .onChange(of: composer.problem) {
            guard let problem = composer.problem else { return }
            var words = AttributedString(problem.words)
            words.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(words).post()
        }
    }

    private var held: some View {
        // One under the other where the two do not fit in a line.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { choices }
            VStack(alignment: .leading, spacing: 0) { choices }
        }
        .tint(.papoLink)
        .padding(.horizontal, 18)
        .padding(.bottom, 4)
    }

    @ViewBuilder private var choices: some View {
        LinkButton(name: "Restore message") {
            Task { await composer.restoreHeld() }
        }
        .accessibilityIdentifier("restore-message")
        LinkButton(name: "Discard unsent message") { composer.discardHeld() }
            .accessibilityIdentifier("discard-message")
    }
}

extension Composer.Problem {
    fileprivate var words: String {
        switch self {
        case .notQueued:
            String(localized: "Could not queue message")
        case .unsettled:
            String(localized: "It’s not clear whether your message was queued")
        case .notRestored:
            String(localized: "Couldn’t restore the message together with what you’ve typed")
        }
    }
}
