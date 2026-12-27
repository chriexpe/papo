//! A sound or a film between its two handles: what is cut away is dimmed, and a finger moves the nearer handle or
//! the playhead. Where they can go is `MediaTrim`'s.

import PapoFFI
import PapoModel
import SwiftUI

struct TrimStage<Content: View>: View {
    let trim: MediaTrim
    /// Where a film begins that cannot begin at the first handle. A dashed line stands there.
    var earlierStartUs: UInt64?
    /// A finger came down, or VoiceOver moves the playhead.
    let touched: () -> Void
    /// What is cut, drawn from its beginning to its end.
    @ViewBuilder let content: Content

    @State private var grip: Grip?
    /// Tells also when iOS takes the touch away.
    @GestureState private var isHeld = false
    /// Whether the handle in the hand stands at the playhead because that is near.
    @State private var isSnapped = false

    /// What a finger holds.
    private struct Grip {
        /// Nil for the playhead.
        let handle: FfiTrimHandle?
        /// From the finger to it, as a share.
        let offset: Double
        /// A handle that begins at the playhead has to be able to leave it.
        let snaps: Bool
    }

    static var contentHeight: CGFloat { 76 }
    private static var height: CGFloat { 168 }
    /// Room for a handle at either end, clear of the edges of the screen.
    private static var rim: CGFloat { 28 }
    private static var handleSize: CGSize { CGSize(width: 14, height: 44) }
    /// How far a finger may be from a handle.
    private static var reach: CGFloat { 24 }
    private static var snapping: CGFloat { 12 }

    var body: some View {
        GeometryReader { stage in
            let width = max(stage.size.width - 2 * Self.rim, 1)
            stageContent(width)
                .frame(width: width, height: Self.contentHeight)
                .position(x: stage.size.width / 2, y: stage.size.height / 2)
                .contentShape(.rect)
                .gesture(finger(width))
                .onChange(of: isHeld) {
                    if !isHeld { (grip, isSnapped) = (nil, false) }
                }
        }
        .frame(height: Self.height)
        .sensoryFeedback(.selection, trigger: isSnapped) { _, isSnapped in isSnapped }
    }

    // MARK: - Drawing

    private func stageContent(_ width: CGFloat) -> some View {
        let kept = trim.keptShares
        let start = width * kept.lowerBound
        let end = width * kept.upperBound
        return ZStack(alignment: .topLeading) {
            content.accessibilityHidden(true)
            shade(from: 0, to: start)
            shade(from: end, to: width)
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(.white, lineWidth: 2)
                .frame(width: max(end - start, 0), height: Self.contentHeight)
                .offset(x: start)
                .accessibilityHidden(true)
            if let earlierStartUs { earlierStart(at: width * trim.share(of: earlierStartUs)) }
            playhead(at: width * trim.playheadShare)
            handle(.start, "Start", at: start)
            handle(.end, "End", at: end)
        }
    }

    private func shade(from start: CGFloat, to end: CGFloat) -> some View {
        Color.black.opacity(0.55)
            .frame(width: max(end - start, 0), height: Self.contentHeight)
            .offset(x: start)
            .accessibilityHidden(true)
    }

    /// The page says it in words.
    private func earlierStart(at place: CGFloat) -> some View {
        Path { path in
            path.move(to: CGPoint(x: place, y: 0))
            path.addLine(to: CGPoint(x: place, y: Self.contentHeight))
        }
        .stroke(.white, style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
        .accessibilityHidden(true)
    }

    private func playhead(at place: CGFloat) -> some View {
        Capsule()
            .fill(.tint)
            .frame(width: 2, height: Self.contentHeight + 20)
            .overlay(alignment: .top) {
                Text(verbatim: formatTrimTime(us: trim.playheadUs))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white)
                    .fixedSize()
                    .offset(y: -18)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .offset(x: place - 1, y: -10)
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue(Text(verbatim: spoken(trim.playheadUs)))
            .accessibilityAdjustableAction { direction in
                touched()
                let second = 1_000_000 / Double(max(trim.durationUs, 1))
                trim.movePlayhead(
                    toShare: trim.playheadShare + (direction == .increment ? second : -second))
            }
            .accessibilityIdentifier("trim-position")
    }

    private func handle(
        _ handle: FfiTrimHandle, _ name: LocalizedStringKey, at place: CGFloat
    ) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(.white)
            .overlay {
                Capsule().fill(.black.opacity(0.35)).frame(width: 2, height: 16)
            }
            .frame(width: Self.handleSize.width, height: Self.handleSize.height)
            .offset(
                x: place - Self.handleSize.width / 2,
                y: (Self.contentHeight - Self.handleSize.height) / 2
            )
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(Text(verbatim: spoken(trim.time(of: handle))))
            .accessibilityAdjustableAction { trim.step(handle, back: $0 == .decrement) }
            .accessibilityIdentifier(handle == .start ? "trim-start" : "trim-end")
    }

    /// Tenths count here, unlike on a player.
    private func spoken(_ time: UInt64) -> String {
        Duration.microseconds(Int64(time)).formatted(
            .units(
                allowed: [.minutes, .seconds], width: .wide,
                fractionalPart: .show(length: 1, rounded: .down)))
    }

    // MARK: - Moving

    private func finger(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { finger in
                let grip = grip ?? taken(at: (finger.startLocation.x - Self.rim) / width, width)
                self.grip = grip
                let share = (finger.location.x - Self.rim) / width + grip.offset
                guard let handle = grip.handle else { return trim.movePlayhead(toShare: share) }
                isSnapped = trim.move(
                    handle, toShare: share, reach: grip.snaps ? Self.snapping / width : 0)
            }
            .updating($isHeld) { _, isHeld, _ in isHeld = true }
    }

    private func taken(at share: Double, _ width: CGFloat) -> Grip {
        touched()
        guard let handle = trim.handle(at: share, reach: Self.reach / width) else {
            return Grip(handle: nil, offset: 0, snaps: false)
        }
        let kept = trim.keptShares
        let place = handle == .start ? kept.lowerBound : kept.upperBound
        return Grip(
            handle: handle, offset: place - share,
            snaps: abs(place - trim.playheadShare) > Self.snapping / width)
    }
}
