//! One picture of the call alone on the screen, whichever way the phone is held. What lies over it goes
//! after three seconds without a touch, and comes back with a tap.

import PapoFFI
import PapoModel
import SwiftUI

struct CallAlone: View {
    let tile: FfiTileKey
    let close: () -> Void

    /// The one that the server sends the picture to.
    private final class Viewer {}

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken
    @State private var viewer = Viewer()
    @State private var showsControls = true
    /// Counts the touches, each of which begins the three seconds anew.
    @State private var touches = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let picture = model.callPictures[tile] {
                CallPictureView(picture: picture).ignoresSafeArea()
            }
        }
        .contentShape(.rect)
        .onTapGesture {
            showsControls.toggle()
            touches += 1
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: person.map(tile.words) ?? ""))
        .accessibilityIdentifier("call-alone")
        .overlay {
            if showsControls || isSpoken { controls.transition(.opacity) }
        }
        .overlay(alignment: .bottomTrailing) {
            // Nobody should wonder why they are not heard.
            if !showsControls, !isSpoken, isMuted {
                CallBadge(icon: "mic-off", side: 24).padding(20).allowsHitTesting(false)
            }
        }
        .animation(.smooth(duration: 0.2), value: showsControls)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .environment(\.colorScheme, .dark)
        .task(id: touches) {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { showsControls = false }
        }
        .onChange(of: shown, initial: true) { _, shown in
            model.call.videos.show(shown, in: viewer)
        }
        .onDisappear { model.call.videos.show([], in: viewer) }
    }

    private var controls: some View {
        ZStack {
            Button(action: close) { CallChipButtonFace(icon: "x") }
                .buttonStyle(.plain)
                .accessibilityLabel("Leave full screen")
                .accessibilityIdentifier("call-alone-close")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if let person {
                CallChip(words: tile.words(for: person))
                    .accessibilityHidden(true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            VStack(spacing: 8) { CallPictureButtons(side: 44) }
                .padding(8)
                .glassEffect(.regular, in: .rect(cornerRadius: 30, style: .continuous))
                .simultaneousGesture(TapGesture().onEnded { touches += 1 })
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .padding(12)
    }

    private var person: FfiCallPerson? {
        model.call.videos.person(of: tile, in: model.call.people)
    }

    private var isMuted: Bool { model.call.settings.map { $0.audio != .live } ?? false }

    /// Nobody looks while the app is in the background.
    private var shown: [FfiTileKey] { phase == .background ? [] : [tile] }
}
