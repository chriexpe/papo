//! What the pill at the top of a voice channel holds, on both of its sides: the way back, Chat and
//! Call, and who is in the call.

import PapoModel
import SwiftUI

struct VoiceChannelTitle<Tools: View>: View {
    let account: OpenAccount
    let sides: ChannelSides
    /// Brings back the call's row where it is folded in here.
    var unfoldCall: (() -> Void)?
    let back: () -> Void
    /// What belongs to the side that shows.
    @ViewBuilder let tools: Tools

    @Environment(AppModel.self) private var model
    @State private var showsPeople = false

    var body: some View {
        HStack(spacing: 0) {
            IconButton("chevron-left", "Back", action: back)
                .accessibilityIdentifier("back")
            SidePicker(sides: sides)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
            tools
            if let unfoldCall {
                CallCapsule(unfold: unfoldCall)
                    .padding(.trailing, 2)
                    .transition(.blurReplace)
            } else if count > 0 {
                people
            }
        }
        .padding(.horizontal, 5)
        .frame(minHeight: 54)
        // Not on the button, which goes with the last person.
        .sheet(isPresented: $showsPeople) {
            CallPeoplePanel(account: account, place: sides.place) { showsPeople = false }
        }
    }

    private var count: Int {
        model.call.people(in: sides.place, of: account.rooms)?.people.count ?? 0
    }

    private var people: some View {
        Button {
            showsPeople = true
        } label: {
            HStack(spacing: 4) {
                Image(decorative: "members")
                Text(count, format: .number)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
            }
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("People in the call")
        .accessibilityValue(Text(count, format: .number))
        .accessibilityIdentifier("call-people")
    }
}
