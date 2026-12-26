//! The running call folded into the title of a page, and of a conversation while older messages are
//! read or something is written: who talks, and the microphone. A tap brings its row back.

import PapoFFI
import PapoModel
import SwiftUI

struct CallCapsule: View {
    let unfold: () -> Void

    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            Button(action: unfold) {
                Group {
                    if talking.isEmpty {
                        Image(decorative: "speaker")
                            .resizable()
                            .frame(width: 18, height: 18)
                            .foregroundStyle(Color.papoAvailable)
                    } else {
                        // One, so that the title beside it keeps its room when others join in.
                        CallTalkers(
                            people: talking, most: 1, size: 20,
                            account: model.call.place.flatMap { model.open[$0.account] })
                    }
                }
                .padding(.leading, 6)
                .frame(minWidth: 36, minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show the call")
            .accessibilityIdentifier("call-capsule")
            CallMicrophoneButton { isOn in
                Image(decorative: isOn ? "mic" : "mic-off")
                    .foregroundStyle(isOn ? Color.primary : .papoDangerText)
                    .frame(width: 42, height: 44)
                    .contentShape(.rect)
            }
        }
        .background { Capsule().fill(Color.papoTile).frame(height: 40) }
        .fixedSize()
    }

    private var talking: [FfiCallPerson] { model.call.talkers.filter(\.isTalking) }
}
