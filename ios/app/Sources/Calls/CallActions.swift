//! What a tap on the call's row unfolds: the video of the others, the own camera and screen, the sound of the call, and the way to
//! its own page.

import PapoModel
import SwiftUI

struct CallActions: View {
    let fold: () -> Void

    @Environment(AppModel.self) private var model
    /// Of the page that the row is on, when that is a voice channel's.
    @Environment(ChannelSides.self) private var sides: ChannelSides?
    @Environment(\.showsCallVideo) private var showsVideo

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if showsVideo, videos.featured != nil, videos.besideMessages == nil {
                Button(action: showVideo) {
                    tile("image", .plain, name: "Show video")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Show video")
                .accessibilityIdentifier("call-show-video")
            }
            CallCameraButton { isOn in
                tile(isOn ? "camera" : "camera-off", isOn ? .on : .plain, name: "Camera")
            }
            CallTurnCameraButton { tile("rotate", .plain, name: "Switch camera") }
            CallShareButton { isOn in
                tile(
                    "screen-share", isOn ? .on : .plain,
                    name: isOn ? "Stop sharing" : "Share screen")
            }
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

    private var videos: CallVideos { model.call.videos }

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
        model.showCall(from: sides)
    }

    private func showVideo() {
        fold()
        withAnimation(.callMotion) { model.call.videos.unfoldBesideMessages() }
    }
}

extension AppModel {
    /// Opens the page of the call that runs. `sides` are those of the page that the person is on, when
    /// that is a voice channel's.
    func showCall(from sides: ChannelSides?) {
        guard let place = call.place else { return }
        if let sides, sides.place == place {
            sides.shown = .call
        } else {
            navigation.open(.conversation(account: place.account, channelId: place.channelId))
        }
    }
}

private nonisolated struct ShowsCallVideoKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the page has a place for a picture of the call.
    var showsCallVideo: Bool {
        get { self[ShowsCallVideoKey.self] }
        set { self[ShowsCallVideoKey.self] = newValue }
    }
}
