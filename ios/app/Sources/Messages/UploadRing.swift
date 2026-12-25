//! How far a file has gone up, drawn around the cross that stops it.

import PapoFFI
import PapoModel
import SwiftUI

/// Lies over a picture as long as its message goes, and dims it.
struct UploadShade: View {
    let name: String
    let progress: FfiAttachmentProgress?
    let message: MessageRow
    let account: OpenAccount

    var body: some View {
        if message.isUnderway {
            ZStack {
                Color.black.opacity(0.4)
                UploadRing(name: name, progress: progress, message: message, account: account)
            }
        }
    }
}

/// White in both looks, since what it lies on is dimmed.
private struct UploadRing: View {
    let name: String
    /// Nil while the file waits: the ring is empty then.
    let progress: FfiAttachmentProgress?
    let message: MessageRow
    let account: OpenAccount

    private let lineWidth: CGFloat = 3

    var body: some View {
        StopUploadButton(name: name, progress: progress, message: message, account: account) {
            ZStack {
                Circle().inset(by: lineWidth / 2).stroke(.white.opacity(0.3), lineWidth: lineWidth)
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: 0, to: progress?.fraction ?? 0)
                    .stroke(.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.1), value: progress?.fraction)
                Image("x").resizable().frame(width: 18, height: 18)
            }
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
        }
    }
}

/// Stops the message that the file belongs to. VoiceOver also hears here how far the file is.
struct StopUploadButton<Label: View>: View {
    let name: String
    let progress: FfiAttachmentProgress?
    let message: MessageRow
    let account: OpenAccount
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: stop) { label }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel upload")
            .accessibilityValue(Text("Uploading \(name), \(percent) %"))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("cancel-upload")
    }

    private func stop() {
        Task {
            // Refused only when the message went meanwhile, or failed, which its row shows.
            try? await account.session.cancelUpload(localId: message.id)
        }
    }

    private var percent: Int { Int((progress?.fraction ?? 0) * 100) }
}
