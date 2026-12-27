//! Sharing the own screen, as the person sees it: the button that starts and stops it, and the card in
//! the place of a picture. A live picture of the own screen would show itself without end.

import PapoFFI
import PapoModel
import SwiftUI

/// Not there where the iPhone cannot do it. iOS asks what to share, and whether to.
struct CallShareButton<Face: View>: View {
    @ViewBuilder let face: (_ isOn: Bool) -> Face

    @Environment(AppModel.self) private var model

    var body: some View {
        if model.screenSharing.isPossible {
            let isOn = model.call.screenTransmission != nil
            Button {
                if isOn {
                    model.screenSharing.stop()
                } else {
                    Task { await model.screenSharing.start() }
                }
            } label: {
                face(isOn)
            }
            .buttonStyle(.plain)
            .disabled(model.call.settings == nil)
            .accessibilityLabel(isOn ? "Stop sharing" : "Share screen")
            .accessibilityIdentifier("call-share")
        }
    }
}

extension CallShareButton where Face == CallButtonFace {
    init() {
        self.init { isOn in CallButtonFace(icon: "screen-share", kind: isOn ? .on : .plain) }
    }
}

/// How the share goes, and the way to end it.
struct CallOwnScreen: View {
    @Environment(AppModel.self) private var model

    private static let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        // One beside the other where the card is low.
        ViewThatFits(in: .vertical) {
            VStack(spacing: 10) {
                Image(decorative: "screen-share").foregroundStyle(Color.papoMuted)
                words
                stop
            }
            VStack(spacing: 6) {
                words
                stop
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.papoTile, in: Self.shape)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("call-own-screen")
    }

    private var words: some View {
        Text(verbatim: model.call.screenTransmission.words)
            .font(.footnote)
            .foregroundStyle(
                model.call.screenTransmission == .suspendedForBandwidth
                    ? Color.papoWarningText : .primary
            )
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("call-share-state")
    }

    private var stop: some View {
        Button(action: model.screenSharing.stop) {
            Text("Stop sharing")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(Color.papoDangerText.opacity(0.22), in: .capsule)
                .foregroundStyle(Color.papoDangerText)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("call-stop-sharing")
    }
}

extension RunningCall {
    /// Nil while the own screen is not shared.
    var screenTransmission: FfiScreenTransmission? {
        if case .running(let call) = standing { call.screenShare } else { nil }
    }
}

extension FfiScreenTransmission? {
    fileprivate var words: String {
        switch self {
        case .sending: String(localized: "You’re sharing your screen")
        case .suspendedForBandwidth: String(localized: "Video paused: weak connection")
        case .starting, .unrecognized, nil: String(localized: "Starting to share your screen…")
        }
    }
}
