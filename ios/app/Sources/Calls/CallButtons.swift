//! What can be done about the call that runs, wherever its buttons are: under the title, folded into
//! it, and at the foot of the call's page.

import PapoFFI
import PapoModel
import SwiftUI

/// An icon on a ground of its own. Off where on is expected is a washed red, and leaving the one
/// solid red. On where off is expected has the accent.
struct CallButtonFace: View {
    enum Kind {
        case plain, off, on, leave
    }

    let icon: String
    var kind = Kind.plain

    var body: some View {
        Image(decorative: icon)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(ground, in: .capsule)
            .contentShape(.capsule)
    }

    private var ink: Color {
        switch kind {
        case .plain: .primary
        case .off: .papoDangerText
        case .on: .papoOnTint
        case .leave: .white
        }
    }

    private var ground: AnyShapeStyle {
        switch kind {
        case .plain: AnyShapeStyle(Color.papoTile)
        case .off: AnyShapeStyle(Color.papoDangerText.opacity(0.22))
        case .on: AnyShapeStyle(.tint)
        case .leave: AnyShapeStyle(Color.papoDanger)
        }
    }
}

/// Turns the own microphone on or off.
struct CallMicrophoneButton<Face: View>: View {
    @ViewBuilder let face: (_ isOn: Bool) -> Face

    @Environment(AppModel.self) private var model

    var body: some View {
        // Not known on the way to the call: then it looks as if nothing was turned off.
        let isOn = model.call.settings.map { $0.audio == .live } ?? true
        Button {
            Task { await model.call.setMicrophone(on: !isOn) }
        } label: {
            face(isOn)
        }
        .buttonStyle(.plain)
        .disabled(model.call.settings == nil)
        .accessibilityLabel(isOn ? "Turn off microphone" : "Turn on microphone")
        .accessibilityIdentifier("call-microphone")
    }
}

extension CallMicrophoneButton where Face == CallButtonFace {
    init() {
        self.init { isOn in
            CallButtonFace(icon: isOn ? "mic" : "mic-off", kind: isOn ? .plain : .off)
        }
    }
}

/// Opens the panel with the sound of the call.
struct CallSoundButton<Face: View>: View {
    @ViewBuilder let face: (_ isOn: Bool) -> Face

    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        let isOn = model.call.settings?.hasSound ?? true
        Button {
            isOpen = true
        } label: {
            face(isOn)
        }
        .buttonStyle(.plain)
        .disabled(model.call.settings == nil)
        .accessibilityLabel("Sound")
        .accessibilityValue(isOn ? Text(verbatim: "") : Text("sound off"))
        .accessibilityIdentifier("call-sound")
        .sheet(isPresented: $isOpen) { CallSoundPanel() }
    }
}

/// Never asks: joining again is one press.
struct CallLeaveButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.call.leave()
        } label: {
            CallButtonFace(icon: "leave-call", kind: .leave)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Leave call")
        .accessibilityIdentifier("call-leave")
    }
}

extension RunningCall {
    /// Nil without a call and on the way to one.
    var settings: FfiCallSettings? {
        if case .running(let call) = standing { call.settings } else { nil }
    }
}

extension FfiCallSettings {
    var hasSound: Bool {
        if case .soundOff = audio { false } else { true }
    }
}
