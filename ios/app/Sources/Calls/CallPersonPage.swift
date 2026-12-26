//! One person of a call: how loud they are for whoever uses this iPhone, and the ways to their profile
//! and their messages. The own person has the profile and what stands behind them in
//! the camera's picture.

import PapoFFI
import PapoModel
import SwiftUI

struct CallPersonPage: View {
    let account: OpenAccount
    let person: FfiCallPerson
    /// Closes the panel. Inside of it `dismiss` leads only one page back.
    let close: () -> Void

    @Environment(AppModel.self) private var model
    @State private var opener = ConversationOpener()

    /// The server refuses a message to somebody whom the account blocks.
    private var canTalk: Bool { !person.isYou && !account.blocks.contains(person.userId) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !person.isYou {
                    PersonVolumeRows(userId: person.userId, name: person.shownName)
                        .padding(.bottom, 14)
                }
                if person.isYou, model.backdrops.isAvailable {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Camera background").fontWeight(.medium)
                        BackdropGrid(backdrops: model.backdrops)
                    }
                    .padding(14)
                    .blockRow()
                    .padding(.bottom, 14)
                }
                NavigationLink(value: person.userId) {
                    ActionRow(icon: "user", name: Text("View profile"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("call-person-profile")
                .blockRow(isLast: !canTalk)
                if canTalk {
                    Button(action: talk) {
                        ActionRow(icon: "chat", name: Text("Message")) {
                            if opener.person != nil { ProgressView() }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(opener.person != nil)
                    .accessibilityIdentifier("call-person-message")
                    .blockRow(isFirst: false)
                }
                if let problem = opener.problem {
                    FeedbackLineView(line: problem, tryAgain: talk)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .setsPanelHeight()
        .navigationDestination(for: String.self) { userId in
            PersonPage(account: account, userId: userId, isTalking: false, close: close)
        }
        .onDisappear { opener.cancel() }
    }

    private func talk() {
        opener.open(with: person.userId, of: account, in: model, close: close)
    }
}

/// Muting somebody leaves their volume where it was.
private struct PersonVolumeRows: View {
    let userId: String
    let name: String

    @Environment(AppModel.self) private var model

    var body: some View {
        let volume = model.volumes[userId]
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Volume").fontWeight(.medium)
                    Spacer(minLength: 8)
                    Text(verbatim: percent(volume))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Color.papoMuted)
                }
                .accessibilityHidden(true)
                Slider(value: loudness, in: 0...Double(PersonVolume.mostPercent)) {
                    Text("Volume for \(name)")
                }
                .accessibilityValue(Text(verbatim: percent(volume)))
                .accessibilityIdentifier("call-person-volume")
                Text("Kept on this iPhone for every call")
                    .font(.caption)
                    .foregroundStyle(Color.papoMuted)
            }
            .padding(14)
            .blockRow(isLast: false)
            Toggle(isOn: isMuted) { Text("Mute for me").fontWeight(.medium) }
                .accessibilityIdentifier("call-person-mute")
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .blockRow(isFirst: false)
        }
    }

    private func percent(_ volume: PersonVolume) -> String {
        (Double(volume.percent) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// In steps of five. As the slider's own steps, iOS would draw a mark for each.
    private var loudness: Binding<Double> {
        Binding(
            get: { Double(model.volumes[userId].percent) },
            set: { model.volumes[userId].percent = Int(($0 / 5).rounded()) * 5 })
    }

    private var isMuted: Binding<Bool> {
        Binding(
            get: { model.volumes[userId].isMuted },
            set: { model.volumes[userId].isMuted = $0 })
    }
}
