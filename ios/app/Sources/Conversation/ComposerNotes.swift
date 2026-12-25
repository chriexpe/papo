//! What the composer says under the field: why the last message did not go, why a file is not in
//! it, and what to do with a message that is held because something else is written there now.

import PapoFFI
import PapoModel
import SwiftUI

struct ComposerNotes: View {
    let composer: Composer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let problem = composer.problem {
                line(problem.words).accessibilityIdentifier("composer-problem")
            }
            if let problem = composer.attachmentProblem {
                line(problem.words).accessibilityIdentifier("attachment-problem")
            }
            if composer.heldCount > 0 { held }
        }
        // It stands beside the field, where the focus stays.
        .onChange(of: composer.problem) { announce(composer.problem?.words) }
        .onChange(of: composer.attachmentProblem) { announce(composer.attachmentProblem?.words) }
    }

    private func line(_ problem: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(decorative: "warning").imageScale(.small)
            Text(verbatim: problem)
        }
        .accessibilityElement(children: .combine)
        .font(.subheadline)
        .foregroundStyle(Color.papoDangerText)
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.bottom, 8)
    }

    private func announce(_ problem: String?) {
        guard let problem else { return }
        var words = AttributedString(problem)
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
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

extension AttachmentProblem {
    fileprivate var words: String {
        let limit = Int64(attachmentLimitBytes()).formatted(.byteCount(style: .memory))
        return switch self {
        case .tooMany:
            String(localized: "Up to \(Int(messageAttachmentLimit())) files per message.")
        case .tooLarge(let name):
            String(localized: "\(name) is over the \(limit) limit.")
        case .tooLargeTogether:
            String(localized: "These files are over \(limit) together.")
        case .unreadable(let name):
            String(localized: "Couldn’t read \(name).")
        case .several(let count):
            String(localized: "Couldn’t add \(count) files.")
        case .noRoom:
            String(localized: "There isn’t enough attachment storage for this file.")
        }
    }
}
