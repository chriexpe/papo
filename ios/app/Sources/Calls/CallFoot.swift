//! The foot of a call's page: the buttons of the call, or what the person arrives with and the way in.

import PapoFFI
import PapoModel
import SwiftUI

struct CallFoot: View {
    let place: CallPlace
    let access: FfiVoiceCapability

    @Environment(AppModel.self) private var model
    /// Nil until the person says otherwise than their settings.
    @State private var chosenToTalk: Bool?
    /// Always starts off, whatever it was the last time.
    @State private var showsCamera = false

    var body: some View {
        if model.call.place == place {
            pill {
                CallMicrophoneButton()
                CallCameraButton()
                CallTurnCameraButton { CallButtonFace(icon: "rotate") }
                CallShareButton()
                CallSoundButton { isOn in
                    CallButtonFace(
                        icon: isOn ? "speaker" : "volume-off", kind: isOn ? .plain : .off)
                }
                CallLeaveButton()
            }
        } else if access == .denied {
            Text("You can’t join this call.")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .frame(minHeight: 48)
                .accessibilityIdentifier("call-denied")
        } else {
            pill {
                microphone.frame(maxWidth: 80)
                camera.frame(maxWidth: 80)
                join
            }
        }
    }

    private func pill(@ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 8) { buttons().frame(minHeight: 48) }
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .glassEffect(.regular, in: .rect(cornerRadius: 32, style: .continuous))
    }

    private var arrivesTalking: Bool { chosenToTalk ?? (model.callSettings.audio == .live) }

    private var microphone: some View {
        Button {
            chosenToTalk = !arrivesTalking
        } label: {
            CallButtonFace(
                icon: arrivesTalking ? "mic" : "mic-off", kind: arrivesTalking ? .plain : .off)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(arrivesTalking ? "Turn off microphone" : "Turn on microphone")
        .accessibilityIdentifier("call-arrival-microphone")
    }

    private var camera: some View {
        Button {
            showsCamera.toggle()
        } label: {
            CallButtonFace(
                icon: showsCamera ? "camera" : "camera-off", kind: showsCamera ? .on : .plain)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showsCamera ? "Turn off camera" : "Turn on camera")
        .accessibilityIdentifier("call-arrival-camera")
    }

    private var join: some View {
        Button {
            var settings = model.callSettings
            settings.audio = arrivesTalking ? .live : .micOff
            settings.cameraOn = showsCamera
            Task { await model.call.join(place, with: settings) }
        } label: {
            Text("Join")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.papoOnTint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.tint, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(joinLabel)
        .accessibilityIdentifier("call-join")
    }

    private var joinLabel: LocalizedStringKey {
        switch (arrivesTalking, showsCamera) {
        case (true, false): "Join the call, microphone on"
        case (false, false): "Join the call, microphone off"
        case (true, true): "Join the call, microphone on, camera on"
        case (false, true): "Join the call, microphone off, camera on"
        }
    }
}
