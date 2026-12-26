//! The call on the lock screen and in the Dynamic Island: which one it is, who talks, the microphone and
//! the way out. A tap anywhere else opens Papo.

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct PapoWidgets: WidgetBundle {
    var body: some Widget { CallActivityWidget() }
}

private struct CallActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CallActivityAttributes.self) { context in
            HStack(spacing: 12) {
                CallSign().frame(width: 40, height: 40).background(.green.opacity(0.2), in: .circle)
                CallWords(channel: context.attributes.channel, state: context.state)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MicrophoneButton(isOn: context.state.isHeard).frame(width: 56)
                LeaveButton().frame(width: 56)
            }
            .padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CallSign().frame(width: 40, height: 40)
                }
                DynamicIslandExpandedRegion(.center) {
                    CallWords(channel: context.attributes.channel, state: context.state)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        MicrophoneButton(isOn: context.state.isHeard)
                        LeaveButton()
                    }
                }
            } compactLeading: {
                CallSign()
            } compactTrailing: {
                Image(decorative: context.state.isHeard ? "mic" : "mic-off")
                    .foregroundStyle(context.state.isHeard ? Color.white : .red)
            } minimal: {
                CallSign()
            }
        }
    }
}

private struct CallSign: View {
    var body: some View {
        Image("speaker").foregroundStyle(.green).accessibilityLabel("Call")
    }
}

private struct CallWords: View {
    let channel: String
    let state: CallActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: channel).font(.headline)
            Text(verbatim: state.line)
                .font(.subheadline)
                .foregroundStyle(state.isTroubled ? Color.orange : .secondary)
        }
        .lineLimit(1)
    }
}

private struct MicrophoneButton: View {
    let isOn: Bool

    var body: some View {
        Button(intent: SetCallMicrophone(isOn: !isOn)) {
            Image(decorative: isOn ? "mic" : "mic-off")
                .foregroundStyle(isOn ? Color.primary : .red)
                .frame(maxWidth: .infinity)
                .frame(minWidth: 52, minHeight: 44)
                .background(isOn ? Color.gray.opacity(0.3) : .red.opacity(0.22), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isOn ? "Turn off microphone" : "Turn on microphone")
    }
}

private struct LeaveButton: View {
    var body: some View {
        Button(intent: LeaveCall()) {
            Image(decorative: "leave-call")
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(minWidth: 52, minHeight: 44)
                .background(.red, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Leave call")
    }
}
