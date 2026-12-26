//! What a tap on the call's row unfolds: the own camera, the sound of the call, and the way to
//! its own page.

import PapoModel
import SwiftUI

struct CallActions: View {
    let place: CallPlace
    let fold: () -> Void

    @Environment(AppModel.self) private var model
    /// Of the page that the row is on, when that is a voice channel's.
    @Environment(ChannelSides.self) private var sides: ChannelSides?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            CallCameraButton { isOn in
                tile(isOn ? "camera" : "camera-off", isOn ? .on : .plain, name: "Camera")
            }
            CallTurnCameraButton { tile("rotate", .plain, name: "Switch camera") }
            CallSoundButton { isOn in
                tile(isOn ? "speaker" : "volume-off", isOn ? .plain : .off, name: "Sound")
            }
            Button(action: open) { tile("fullscreen", .plain, name: "Open call") }
                .buttonStyle(.plain)
                .accessibilityLabel("Open call")
                .accessibilityIdentifier("call-open")
        }
        .padding([.horizontal, .bottom], 8)
    }

    private func tile(
        _ icon: String, _ kind: CallButtonFace.Kind, name: LocalizedStringKey
    ) -> some View {
        VStack(spacing: 4) {
            CallButtonFace(icon: icon, kind: kind).frame(height: 44)
            Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    private func open() {
        fold()
        if let sides, sides.place == place {
            sides.shown = .call
        } else {
            model.navigation.open(
                .conversation(account: place.account, channelId: place.channelId))
        }
    }
}
