//! The button that is held to talk, which floats over every screen while a call waits for it. It is
//! outside the pages, so that a hold goes on while a page under it scrolls or goes. What UIKit puts over
//! the whole app needs one of its own; all of them share the hold, which `TalkButtonPlace` keeps.

import PapoModel
import SwiftUI

struct TalkButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    private static let size: CGFloat = 64
    /// Clear of the tab bar, and of the field of the search over it.
    private static let usualHeight: CGFloat = 132

    var body: some View {
        let talking = model.call.talking
        GeometryReader { screen in
            let height = place.heldHeight ?? height(on: screen.size)
            ZStack {
                if let talking {
                    face(isSending: talking == .sending)
                        .overlay { touches(talking, at: height) }
                        .padding(.horizontal, 12)
                        .padding(.bottom, height)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner)
            .animation(.smooth(duration: 0.25), value: height)
            .animation(.smooth(duration: 0.25), value: talking == nil)
        }
        // The microphone went off, or the call ended or made room for another one.
        .onChange(of: talking == nil) { lose() }
        .onChange(of: phase) { if phase != .active { lose() } }
        .onDisappear { lose() }
    }

    private var place: TalkButtonPlace { model.talkButton }

    private var corner: Alignment {
        model.settings.voice.talkSide == .left ? .bottomLeading : .bottomTrailing
    }

    /// Over whatever the page has down there, and never up in the title.
    private func height(on screen: CGSize) -> CGFloat {
        let wanted = max(Self.usualHeight, place.clearance + 12)
        return max(0, min(wanted, screen.height - Self.size - 70))
    }

    /// Solid, because it can lie on glass. Accent only while the engine really sends.
    private func face(isSending: Bool) -> some View {
        Image(decorative: "mic")
            .resizable()
            .frame(width: 28, height: 28)
            .foregroundStyle(isSending ? Color.papoOnTint : .primary)
            .frame(width: Self.size, height: Self.size)
            .background(isSending ? Color.papoLink : .papoTile, in: .circle)
            .overlay { Circle().strokeBorder(.primary.opacity(0.12)) }
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            // Whether somebody is heard is not to be guessed from a fade.
            .animation(nil, value: isSending)
            .accessibilityHidden(true)
    }

    private func touches(_ talking: RunningCall.Talking, at height: CGFloat) -> some View {
        TalkTouches(
            isSending: talking == .sending,
            press: { press(at: height) }, letGo: letGo, lose: lose,
            toggle: {
                // The engine ends a hold by itself when it loses the microphone.
                if place.heldHeight != nil, talking == .sending {
                    letGo()
                } else {
                    press(at: height)
                }
            })
    }

    private func press(at height: CGFloat) {
        place.heldHeight = height
        model.call.holdToTalk()
    }

    private func letGo() {
        guard place.heldHeight != nil else { return }
        place.heldHeight = nil
        model.call.letGoOfTalk()
    }

    /// Nobody let go, so nothing more is sent, not even for the release delay.
    private func lose() {
        guard place.heldHeight != nil else { return }
        place.heldHeight = nil
        model.call.loseHoldOfTalk()
    }
}

/// UIKit's touches: SwiftUI does not say when iOS takes a finger away from a gesture.
private struct TalkTouches: UIViewRepresentable {
    let isSending: Bool
    let press: () -> Void
    let letGo: () -> Void
    let lose: () -> Void
    /// VoiceOver has no hold, nor have the switches and the keyboard that press buttons.
    let toggle: () -> Void

    func makeUIView(context: Context) -> Area { Area() }

    func updateUIView(_ area: Area, context: Context) {
        area.answers = self
        area.accessibilityValue =
            isSending ? String(localized: "Sending your voice") : String(localized: "Not sending")
    }

    final class Area: UIView {
        fileprivate var answers: TalkTouches?
        /// How far a finger may slide and still hold, in points: across the button and a bit further.
        private static let slack: CGFloat = 80
        /// In the window, because the button moves when the keyboard under it goes.
        private var start = CGPoint.zero

        fileprivate init() {
            super.init(frame: .zero)
            isAccessibilityElement = true
            accessibilityTraits = .button
            accessibilityLabel = String(localized: "Hold to talk")
            accessibilityHint = String(localized: "Starts and stops sending your voice")
            accessibilityIdentifier = "hold-to-talk"
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not made from a nib") }

        override func accessibilityActivate() -> Bool {
            answers?.toggle()
            return true
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesBegan(touches, with: event)
            guard let finger = touches.first else { return }
            start = finger.location(in: nil)
            answers?.press()
        }

        /// A finger that slid off does not hold again when it comes back.
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesMoved(touches, with: event)
            guard let finger = touches.first else { return }
            let place = finger.location(in: nil)
            if hypot(place.x - start.x, place.y - start.y) > Self.slack { answers?.letGo() }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesEnded(touches, with: event)
            answers?.letGo()
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            super.touchesCancelled(touches, with: event)
            answers?.lose()
        }
    }
}
