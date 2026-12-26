//! The microphone at the end of an empty field, which becomes Stop while a voice message is recorded.
//! It records from the moment it is touched: a finger that stays records until it lets go, and a tap
//! until the next one.

import PapoModel
import SwiftUI

struct RecordButton: View {
    let recorder: VoiceRecorder
    /// Whether what is recorded now goes into this field.
    let isRecording: Bool
    let start: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// Since when the finger that began the recording lies on the button.
    @State private var pressed: ContinuousClock.Instant?

    var body: some View {
        ZStack {
            if isRecording {
                StopFace(isBusy: recorder.progress.isFinishing)
                    .transition(.composerFace(reducesMotion: reducesMotion))
            } else {
                Image("mic")
                    .foregroundStyle(Color.papoMuted)
                    .transition(.composerFace(reducesMotion: reducesMotion))
            }
        }
        .frame(width: 48, height: 48)
        .animation(.composerFace, value: isRecording)
        .overlay { TouchArea(touched: touch, released: release) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isRecording ? "Stop recording" : "Record a voice message")
        // The second one keeps VoiceOver from talking into the recording.
        .accessibilityAddTraits(isRecording ? .isButton : [.isButton, .startsMediaSession])
        .accessibilityAction { if isRecording { recorder.stop() } else { start() } }
        .accessibilityIdentifier(isRecording ? "stop-recording" : "record")
    }

    private func touch() {
        guard !isRecording else { return }
        pressed = .now
        start()
    }

    /// A finger that iOS took away has let go as well: nobody would know that it goes on.
    private func release(wasTakenAway: Bool) {
        if let pressed {
            self.pressed = nil
            recorder.letGo(after: wasTakenAway ? .seconds(1) : .now - pressed)
        } else if !wasTakenAway {
            recorder.stop()
        }
    }
}

private struct StopFace: View {
    let isBusy: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.papoDanger)
                .frame(width: 40, height: 40)
            if isBusy {
                ProgressView().controlSize(.small).tint(.white)
            } else {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(.white)
                    .frame(width: 14, height: 14)
            }
        }
    }
}

/// Tells when a finger comes and goes. UIKit's, because it holds on to the finger: wherever that moves,
/// nothing scrolls and no swipe goes back, and the button may move away under it with the keyboard.
private struct TouchArea: UIViewRepresentable {
    let touched: () -> Void
    let released: (_ wasTakenAway: Bool) -> Void

    func makeUIView(context: Context) -> Area { Area() }

    func updateUIView(_ area: Area, context: Context) {
        (area.touched, area.released) = (touched, released)
    }

    final class Area: UIView {
        fileprivate var touched: (() -> Void)?
        fileprivate var released: ((Bool) -> Void)?

        fileprivate init() {
            super.init(frame: .zero)
            let finger = UILongPressGestureRecognizer(target: self, action: #selector(moved(_:)))
            finger.minimumPressDuration = 0
            addGestureRecognizer(finger)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not made from a nib") }

        @objc private func moved(_ finger: UILongPressGestureRecognizer) {
            switch finger.state {
            case .began: touched?()
            case .ended: released?(false)
            case .cancelled: released?(true)
            default: break
            }
        }
    }
}
