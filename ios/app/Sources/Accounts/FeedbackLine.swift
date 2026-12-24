//! The one line that says what went wrong or what to know, with at most one thing to do about it.
//! Which words go with which problem is in `FeedbackWording`.

import SwiftUI

struct FeedbackLine: Equatable {
    enum Tone {
        case danger, warning
    }

    enum Action: Equatable {
        case tryAgain
        case open(serverId: String)
        /// The app's page in iOS's Settings.
        case openSettings
    }

    let text: LocalizedStringResource
    var tone = Tone.danger
    var action: Action?
}

/// Spoken by VoiceOver when it appears or changes.
struct FeedbackLineView: View {
    let line: FeedbackLine
    var identifier = "feedback"
    var tryAgain: () -> Void = {}
    var open: (_ serverId: String) -> Void = { _ in }

    @Environment(\.openURL) private var openURL

    var body: some View {
        // The action goes under the words when both do not fit in one line.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                words
                action
            }
            VStack(alignment: .leading, spacing: 0) {
                words
                action
            }
        }
        .onChange(of: line, initial: true) { announce() }
    }

    private var words: some View {
        Text(line.text)
            .font(.subheadline)
            .foregroundStyle(line.tone == .danger ? Color.papoDangerText : .papoWarningText)
            .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var action: some View {
        switch line.action {
        case .tryAgain:
            LinkButton(name: "Try again", action: tryAgain)
                .accessibilityIdentifier("try-again")
        case .open(let serverId):
            LinkButton(name: "Open") { open(serverId) }
                .accessibilityIdentifier("open-server")
        case .openSettings:
            LinkButton(name: "Open Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    openURL(settings)
                }
            }
            .accessibilityIdentifier("open-settings")
        case nil:
            EmptyView()
        }
    }

    private func announce() {
        var words = AttributedString(localized: line.text)
        // The focus moves to a field at the same moment, and its name would cut this off.
        words.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(words).post()
    }
}
