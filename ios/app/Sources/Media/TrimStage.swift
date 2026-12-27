//! A sound between its two handles: what is cut away is dimmed, and a finger moves the nearer handle or
//! the playhead. Where they can go is `SoundTrim`'s.

import PapoFFI
import PapoModel
import SwiftUI

struct TrimStage: View {
    let trim: SoundTrim
    /// Nil draws a flat line.
    let waveform: FfiWaveform?
    /// A finger came down.
    let touched: () -> Void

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

    static let height: CGFloat = 168
    private static let soundHeight: CGFloat = 76
    /// Room for a handle at either end, clear of the edges of the screen.
    private static let rim: CGFloat = 28
    private static let handleSize = CGSize(width: 14, height: 44)
    /// How far a finger may be from a handle.
    private static let reach: CGFloat = 24
    private static let snapping: CGFloat = 12

    var body: some View {
        GeometryReader { stage in
            let width = max(stage.size.width - 2 * Self.rim, 1)
            sound(width)
                .frame(width: width, height: Self.soundHeight)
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

    private func sound(_ width: CGFloat) -> some View {
        let kept = trim.keptShares
        let start = width * kept.lowerBound
        let end = width * kept.upperBound
        return ZStack(alignment: .topLeading) {
            WaveformView(waveform: waveform, tinted: 0...1)
                .tint(.white.opacity(0.85))
                .accessibilityHidden(true)
            shade(from: 0, to: start)
            shade(from: end, to: width)
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(.white, lineWidth: 2)
                .frame(width: max(end - start, 0), height: Self.soundHeight)
                .offset(x: start)
                .accessibilityHidden(true)
            playhead(at: width * trim.playheadShare)
            handle(.start, "Start", at: start)
            handle(.end, "End", at: end)
        }
    }

    private func shade(from start: CGFloat, to end: CGFloat) -> some View {
        Color.black.opacity(0.55)
            .frame(width: max(end - start, 0), height: Self.soundHeight)
            .offset(x: start)
            .accessibilityHidden(true)
    }

    private func playhead(at place: CGFloat) -> some View {
        Capsule()
            .fill(.tint)
            .frame(width: 2, height: Self.soundHeight + 20)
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
                y: (Self.soundHeight - Self.handleSize.height) / 2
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
