//! What the composer says under the field: why the last message did not go, why a file is not in
//! it, and what to do with a message that is held because something else is written there now.

import PapoFFI
import PapoModel
import SwiftUI

struct ComposerNotes: View {
    let composer: Composer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let problem {
                line(problem).accessibilityIdentifier("composer-problem")
            }
            if let filesProblem {
                line(filesProblem).accessibilityIdentifier("attachment-problem")
            }
            if let recordingProblem {
                line(recordingProblem).accessibilityIdentifier("recording-problem")
            }
            if let share = composer.awaitedShare, composer.edit == nil {
                waiting(share.formatted(.percent.precision(.fractionLength(0))))
            }
            if composer.heldCount > 0, composer.edit == nil { held }
        }
        // It stands beside the field, where the focus stays.
        .onChange(of: problem) { if let problem { speak(problem) } }
        .onChange(of: filesProblem) { if let filesProblem { speak(filesProblem) } }
        .onChange(of: recordingProblem) { if let recordingProblem { speak(recordingProblem) } }
    }

    /// The message left the field and is in no list yet.
    private func waiting(_ share: String) -> some View {
        HStack(spacing: 12) {
            Text("Your message goes once its files are ready · \(share)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.papoMuted)
                .accessibilityIdentifier("awaited-files")
            Spacer(minLength: 0)
            LinkButton(name: "Cancel") { composer.takeBack() }
                .tint(.papoLink)
                .accessibilityIdentifier("take-back")
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.bottom, 4)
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

    /// Of the edit, while there is one: the field shows nothing of the draft then.
    private var problem: String? {
        guard let edit = composer.edit else { return composer.problem?.words }
        if edit.isGone { return String(localized: "This message was deleted.") }
        return edit.isRefused ? String(localized: "Couldn’t save your edit.") : nil
    }

    /// Why a file of the draft was left out. An edit has no files, so it waits until that ends.
    private var filesProblem: String? {
        composer.edit == nil ? composer.attachmentProblem?.words : nil
    }

    /// What became of the last voice message. An edit has none.
    private var recordingProblem: String? {
        composer.edit == nil ? composer.recordingProblem?.words : nil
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
        case .metadataStays:
            String(
                localized:
                    "Couldn’t remove the metadata of a file. Turn that off in its options, or take it out."
            )
        case .cutFailed:
            String(
                localized:
                    "Couldn’t apply your edits to a file. Undo them in its options, or take it out."
            )
        case .oversized:
            String(
                localized:
                    "A video is too large to be sent as it is. Tap it to trim it or make it smaller."
            )
        case .tooLargeTogether:
            AttachmentProblem.tooLargeTogether.words
        case .cardsBroken:
            String(localized: "Couldn’t send your embeds as they are. Open them to see why.")
        case .unsettled:
            String(localized: "It’s not clear whether your message was queued")
        case .notRestored:
            String(localized: "Couldn’t restore the message together with what you’ve typed")
        }
    }
}

extension AttachmentProblem {
    fileprivate var words: String {
        let limit = attachmentLimit
        return switch self {
        case .tooMany:
            String(localized: "Up to \(Int(messageAttachmentLimit())) files per message.")
        case .tooLarge(let name):
            String(localized: "\(name) is over the \(limit) limit.")
        case .tooLargeToEdit(let name):
            String(localized: "\(name) is too large to be sent, even made smaller.")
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

/// The most that one file may be, in the person's language.
nonisolated var attachmentLimit: String {
    Int64(attachmentLimitBytes()).formatted(.byteCount(style: .memory))
}
