//! How far a file has gone up, drawn around the cross that stops it.

import PapoFFI
import PapoModel
import SwiftUI

/// Over a picture that is dimmed, and white for that reason in both looks.
struct UploadRing: View {
    let name: String
    /// Nil while the file waits: the ring is empty then.
    let progress: FfiAttachmentProgress?
    let stop: () -> Void

    private let lineWidth: CGFloat = 3

    var body: some View {
        StopUploadButton(name: name, progress: progress, stop: stop) {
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
    let stop: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: stop) { label }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel upload")
            .accessibilityValue(Text("Uploading \(name), \(percent) %"))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("cancel-upload")
    }

    private var percent: Int { Int((progress?.fraction ?? 0) * 100) }
}
