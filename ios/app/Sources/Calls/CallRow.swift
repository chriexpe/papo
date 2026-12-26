//! The running call as the second row of the top pill: who talks, which call it is, the microphone and
//! the way out. A tap on it unfolds the rest of what can be done. Once the call is over the row says
//! so, and offers the way back, until the person moves on.

import PapoFFI
import PapoModel
import SwiftUI

/// Nothing without a call. `TopPill` puts it under the title of every screen.
struct CallRow: View {
    static let height: CGFloat = 52

    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.call.phase {
        case .none:
            EmptyView()
        case .on(let place):
            // The next call starts with a row alone.
            RunningCallRow(place: place).id(place)
        case .over(let place):
            // Nobody signs in again only to go back into a call.
            if model.open[place.account] != nil, let after = model.call.after(place) {
                PastCallRow(place: place, after: after)
            }
        }
    }
}

private struct RunningCallRow: View {
    let place: CallPlace

    @State private var isUnfolded = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.callMotion) { isUnfolded.toggle() }
                } label: {
                    CallSummary(place: place)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isUnfolded ? "Hide call details" : "Show call details")
                .accessibilityIdentifier("call-row")
                CallMicrophoneButton().frame(width: 44, height: 40)
                CallLeaveButton().frame(width: 52, height: 40)
            }
            .padding(.leading, 14)
            .padding(.trailing, 7)
            .frame(minHeight: CallRow.height)
            if isUnfolded {
                CallActions(place: place) {
                    withAnimation(.callMotion) { isUnfolded = false }
                }
                .transition(.blurReplace)
            }
        }
        .overlay(alignment: .top) { Divider() }
    }
}

/// Who talks, which call it is, and one line about it.
private struct CallSummary: View {
    let place: CallPlace

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let line = model.call.line ?? .trouble(.connecting)
        HStack(spacing: 10) {
            if !recent.isEmpty {
                CallTalkers(
                    people: recent, most: 3, size: 26, account: model.open[place.account])
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: model.channelName(of: place))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if line.isBusy { ProgressView().controlSize(.mini) }
                    Text(verbatim: line.words)
                        .font(.caption)
                        .foregroundStyle(line.colour)
                        .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text("Call in \(model.channelName(of: place)), \(line.words)"))
    }

    private var recent: [FfiCallPerson] { model.call.people.recent }
}

/// Said until the person moves on, or closes it when something went wrong.
private struct PastCallRow: View {
    let place: CallPlace
    let after: FfiAfterCall

    @Environment(AppModel.self) private var model

    var body: some View {
        // Large text needs a line of its own for the ways on.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                words
                Spacer(minLength: 0)
                ways
            }
            VStack(alignment: .leading, spacing: 0) {
                words
                HStack(spacing: 8) { ways }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 16)
        .padding(.trailing, 5)
        .frame(minHeight: CallRow.height)
        .overlay(alignment: .top) { Divider() }
    }

    private var words: some View {
        Group {
            if let setback = after.setback {
                Text(verbatim: setback.words)
                    .foregroundStyle(after.failed ? Color.papoDangerText : .secondary)
            } else {
                Text("You left \(model.channelName(of: place))").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .padding(.vertical, 6)
        .accessibilityIdentifier("call-over")
    }

    @ViewBuilder private var ways: some View {
        if let retry = after.retry, mayJoin {
            Button {
                Task { await model.call.join(place, with: model.callSettings) }
            } label: {
                Text(retry == .rejoin ? "Rejoin" : "Try again")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.papoLink)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("call-again")
        }
        if after.setback != nil {
            IconButton("x", "Dismiss") {
                withAnimation(.callMotion) { model.call.forgetPast() }
            }
            .accessibilityIdentifier("call-dismiss")
        }
    }

    private var mayJoin: Bool {
        model.open[place.account]?.rooms.access(to: place.channelId) != .denied
    }
}

extension RunningCall {
    /// What the row is about, which changes much less often than what it says.
    enum Phase: Equatable {
        case none
        case on(CallPlace)
        case over(CallPlace)
    }

    var phase: Phase {
        if let place { return .on(place) }
        if case .over(let place, _) = standing { return .over(place) }
        return .none
    }
}

extension View {
    /// Moves what is under the pill together with it when the call comes or goes.
    func movesWithCall() -> some View { modifier(MovesWithCall()) }
}

private struct MovesWithCall: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.animation(.callMotion, value: model.call.phase)
    }
}

extension Animation {
    /// How the pill grows and shrinks with the call.
    static var callMotion: Animation {
        UIAccessibility.isReduceMotionEnabled ? .smooth : .bouncy(duration: 0.45)
    }
}
