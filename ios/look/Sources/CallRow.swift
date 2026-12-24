//! The call inside the top pill: the running row, its actions, how it ended, and the small capsule
//! it folds into.

import SwiftUI

struct CallRow: View {
    @Environment(LookModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            if model.call == .left {
                left
            } else {
                running
                if model.callActionsShown {
                    actions.transition(.blurReplace)
                }
            }
        }
    }

    private var running: some View {
        HStack(spacing: 8) {
            Button {
                model.callActionsShown.toggle()
            } label: {
                HStack(spacing: 12) {
                    Picture(.priya, size: 26, talking: true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Prep table").font(.subheadline.weight(.semibold))
                        Text("Priya is talking · 3 here")
                            .font(.caption)
                            .foregroundStyle(Color.papoMuted)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("call")
            MicrophoneButton(width: 44)
                .background(Color.papoTile, in: .capsule)
            Button {
                model.leaveCall()
            } label: {
                Image("leave-call")
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 40)
                    .background(Color.papoLeave, in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave the call")
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(minHeight: 52)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            action("camera", "Camera")
            action("speaker", "Sound")
            action("fullscreen", "Open call")
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private func action(_ icon: String, _ name: LocalizedStringKey) -> some View {
        Button {
        } label: {
            VStack(spacing: 4) {
                Image(icon)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.papoTile, in: .capsule)
                Text(name).font(.caption).foregroundStyle(Color.papoMuted)
            }
        }
        .buttonStyle(.plain)
    }

    private var left: some View {
        HStack {
            Text("You left Prep table").font(.subheadline)
            Spacer()
            Button("Rejoin") { model.call = .running }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 52)
    }
}

/// The call folded into a conversation's title row: who is talking, and the microphone.
struct CallCapsule: View {
    let open: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                Picture(.priya, size: 20, talking: true)
                    .frame(width: 36, height: 40)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show the call")
            MicrophoneButton(width: 42)
        }
        .background(Color.papoTile, in: .capsule)
    }
}

private struct MicrophoneButton: View {
    @Environment(LookModel.self) private var model
    let width: CGFloat

    var body: some View {
        Button {
            model.microphoneOn.toggle()
        } label: {
            Image(model.microphoneOn ? "mic" : "mic-off")
                .contentTransition(.opacity)
                .foregroundStyle(model.microphoneOn ? AnyShapeStyle(.primary) : AnyShapeStyle(.red))
                .frame(width: width, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.microphoneOn ? "Microphone on" : "Microphone off")
    }
}
