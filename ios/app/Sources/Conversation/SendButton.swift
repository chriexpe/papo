//! The button that sends what is written. It comes with the first thing there is to send, and turns
//! while the message goes into the outbox.

import SwiftUI

struct SendButton: View {
    let isReady: Bool
    let isSending: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var shows: Bool { isReady || isSending }

    var body: some View {
        ZStack {
            if shows {
                Button(action: action) {
                    SendingFace(icon: "arrow-up", isBusy: isSending)
                }
                .buttonStyle(.plain)
                .disabled(!isReady)
                .accessibilityLabel(isSending ? "Sending…" : "Send")
                .accessibilityIdentifier("send")
                .transition(.composerFace(reducesMotion: reducesMotion))
            }
        }
        .animation(.composerFace, value: shows)
    }
}

extension Animation {
    /// How the button at the end of the field takes another face.
    static let composerFace = Animation.spring(response: 0.257, dampingFraction: 0.55)
}

extension AnyTransition {
    static func composerFace(reducesMotion: Bool) -> AnyTransition {
        let fade = AnyTransition.opacity.animation(.easeOut(duration: 0.12))
        return reducesMotion ? fade : .scale(scale: 0.6).combined(with: fade)
    }
}

/// A filled circle with an icon in it, or with a spinner in its place.
struct SendingFace: View {
    let icon: String
    let isBusy: Bool

    var body: some View {
        ZStack {
            Circle().fill(.tint).frame(width: 40, height: 40)
            if isBusy {
                ProgressView().controlSize(.small).tint(.papoOnTint)
            } else {
                Image(icon).foregroundStyle(Color.papoOnTint)
            }
        }
        .frame(width: 48, height: 48)
        .contentShape(.circle)
    }
}
