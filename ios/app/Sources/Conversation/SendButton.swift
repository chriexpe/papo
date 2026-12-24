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
                    face.frame(width: 48, height: 48).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(!isReady)
                .accessibilityLabel(isSending ? "Sending…" : "Send")
                .accessibilityIdentifier("send")
                .transition(arrival)
            }
        }
        .animation(.spring(response: 0.257, dampingFraction: 0.55), value: shows)
    }

    private var face: some View {
        ZStack {
            Circle().fill(.tint).frame(width: 40, height: 40)
            if isSending {
                ProgressView().controlSize(.small).tint(.papoOnTint)
            } else {
                Image("arrow-up").foregroundStyle(Color.papoOnTint)
            }
        }
    }

    private var arrival: AnyTransition {
        let fade = AnyTransition.opacity.animation(.easeOut(duration: 0.12))
        return reducesMotion ? fade : .scale(scale: 0.6).combined(with: fade)
    }
}
