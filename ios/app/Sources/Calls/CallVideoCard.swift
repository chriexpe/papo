//! The picture that stands out in the call, shown over a conversation: somebody's screen inside the pill
//! at the top, between the title and the call's row, or somebody's camera on a small card under it. A
//! tap opens the call, a flick upwards folds it away.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI

/// A screen is as wide as the pill, since it is there to be read.
struct CallScreenInPill: View {
    let tile: FfiTileKey

    @Environment(AppModel.self) private var model

    var body: some View {
        CallVideoCard(tile: tile, gravity: .resizeAspect)
            .aspectRatio(shape, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .frame(maxHeight: 240)
            .background(.black)
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
    }

    private var shape: CGFloat {
        max(model.callPictures.shapes[tile].map { CGFloat($0) } ?? 16 / 9, 4 / 3)
    }
}

/// A face needs less room, and may lose its edges.
struct CallCameraCard: View {
    let tile: FfiTileKey

    @Environment(AppModel.self) private var model

    private static let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        CallVideoCard(tile: tile, gravity: .resizeAspectFill)
            .frame(width: 176, height: 176 / ratio)
            .background(Color.papoTile)
            .clipShape(Self.shape)
            .overlay {
                if model.call.videos.person(of: tile, in: model.call.people)?.isTalking == true {
                    Self.shape.strokeBorder(Color.papoAvailable, lineWidth: 2)
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    }

    private var ratio: CGFloat {
        min(max(model.callPictures.shapes[tile].map { CGFloat($0) } ?? 1, 3 / 4), 16 / 9)
    }
}

private struct CallVideoCard: View {
    let tile: FfiTileKey
    let gravity: AVLayerVideoGravity

    /// The one that the server sends the picture to.
    private final class Viewer {}

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    /// Of the page under it, when that is a voice channel's.
    @Environment(ChannelSides.self) private var sides: ChannelSides?
    @State private var viewer = Viewer()

    var body: some View {
        ZStack {
            Color.clear
            if let picture = model.callPictures[tile] {
                CallPictureView(picture: picture, gravity: gravity)
            }
        }
        .contentShape(.rect)
        .onTapGesture { model.showCall(from: sides) }
        .gesture(
            DragGesture(minimumDistance: 12).onEnded { drag in
                if drag.translation.height < -40 { fold() }
            }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: words))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Open call")
        .accessibilityIdentifier("call-video")
        .overlay(alignment: .topLeading) {
            Button(action: fold) {
                Image(decorative: "chevron-down")
                    .resizable()
                    .frame(width: 16, height: 16)
                    .rotationEffect(.degrees(180))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(
                        .black.opacity(0.55), in: .rect(cornerRadius: 8, style: .continuous)
                    )
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fold the video away")
            .accessibilityIdentifier("call-video-fold")
        }
        .overlay(alignment: .bottomLeading) {
            Text(verbatim: words)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(minHeight: 20)
                .background(.black.opacity(0.55), in: .rect(cornerRadius: 8, style: .continuous))
                .padding(6)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .bottomTrailing) {
            if let talking {
                CallFace(
                    person: talking, size: 40,
                    account: model.call.place.flatMap { model.open[$0.account] }
                )
                .padding(10)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.2), value: talking?.userId)
        .onChange(of: shown, initial: true) { _, shown in
            model.call.videos.show(shown, in: viewer)
        }
        .onDisappear { model.call.videos.show([], in: viewer) }
    }

    /// Nobody looks while the app is in the background.
    private var shown: [FfiTileKey] { phase == .background ? [] : [tile] }

    /// Who talks and is not to be seen in the picture itself.
    private var talking: FfiCallPerson? {
        guard tile.kind == .screen else { return nil }
        return model.call.talkers.first(where: \.isTalking)
    }

    private var words: String {
        let name =
            model.call.videos.person(of: tile, in: model.call.people)?.shownName
            ?? String(localized: "Someone")
        return tile.kind == .screen ? String(localized: "\(name)’s screen") : name
    }

    private func fold() {
        withAnimation(.callMotion) { model.call.videos.foldBesideMessages() }
    }
}

extension CallVideos {
    /// Whose it is.
    func person(of tile: FfiTileKey, in people: CallPeople) -> FfiCallPerson? {
        people.people.first { $0.userId == tile.userId }
    }
}
