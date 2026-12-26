//! The camera of whoever uses this iPhone in the call: on and off, and which of the two.

import PapoFFI
import PapoModel
import SwiftUI

/// Shows the person to the others, or stops it.
struct CallCameraButton<Face: View>: View {
    @ViewBuilder let face: (_ isOn: Bool) -> Face

    @Environment(AppModel.self) private var model

    var body: some View {
        let isOn = model.call.settings?.cameraOn ?? false
        Button {
            Task { await model.call.setCamera(on: !isOn) }
        } label: {
            face(isOn)
        }
        .buttonStyle(.plain)
        .disabled(model.call.settings == nil)
        .accessibilityLabel(isOn ? "Turn off camera" : "Turn on camera")
        .accessibilityIdentifier("call-camera")
    }
}

extension CallCameraButton where Face == CallButtonFace {
    init() {
        self.init { isOn in
            CallButtonFace(icon: isOn ? "camera" : "camera-off", kind: isOn ? .on : .plain)
        }
    }
}

/// Between the camera at the front and the one at the back. Only there while the camera is on.
struct CallTurnCameraButton<Face: View>: View {
    @ViewBuilder let face: () -> Face

    @Environment(AppModel.self) private var model

    var body: some View {
        if model.call.settings?.cameraOn == true {
            Button(action: model.call.turnCameraAround, label: face)
                .buttonStyle(.plain)
                .accessibilityLabel("Switch camera")
                .accessibilityIdentifier("call-turn-camera")
        }
    }
}

extension RunningCall {
    /// Nil while the own camera is off.
    var cameraTransmission: FfiCameraTransmission? {
        if case .running(let call) = standing { call.cameraTransmission } else { nil }
    }
}
