//! The two glass buttons over the end of the messages: the hourglass, whose rim drains as skipped
//! messages are read, and the way down, which it melts into when none are left.

import PapoModel
import SwiftUI

struct CatchUpButtons: View {
    /// Whether messages were skipped.
    let isBehind: Bool
    /// How many of them are left, from 0 to 1; nil while that is unknown.
    let share: Double?
    let marks: CatchUpMarks?
    let wayDown: WayDown?
    let goToOldest: () -> Void
    let goDown: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Namespace private var glass

    var body: some View {
        let motion: Animation = reducesMotion ? .smooth(duration: 0.25) : .bouncy(duration: 0.45)
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 8) {
                if isBehind { hourglass }
                if let wayDown { down(wayDown) }
            }
        }
        .buttonStyle(.plain)
        .animation(motion, value: isBehind)
        .animation(motion, value: wayDown)
    }

    private var hourglass: some View {
        Button(action: goToOldest) {
            Image("hourglass").frame(width: 48, height: 48).contentShape(.circle)
        }
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("oldest", in: glass)
        .overlay { rim }
        .accessibilityLabel("Go to oldest unread message in catch-up block")
        .accessibilityValue(Text(verbatim: marks?.remaining.map(String.init) ?? ""))
        .accessibilityIdentifier("oldest-skipped")
    }

    private func down(_ way: WayDown) -> some View {
        let clears = way == .clearsCatchUp
        return Button(action: goDown) {
            Image(clears ? "check-all" : "arrow-down")
                .foregroundStyle(clears ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .contentTransition(.opacity)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("newest", in: glass)
        .accessibilityLabel(name(of: way))
        .accessibilityIdentifier("way-down")
    }

    private func name(of way: WayDown) -> LocalizedStringKey {
        switch way {
        case .firstNew: "Go to first new message"
        case .newest: "Latest messages"
        case .clearsCatchUp: "Clear catch-up block"
        }
    }

    /// How many are left, drawn while one of them is near. Only its ground when nobody knows.
    private var rim: some View {
        let isNear = marks.map { $0.above > 0 || $0.below > 0 } ?? false
        return ZStack {
            Circle().inset(by: 1.1).stroke(.tint.opacity(0.16), lineWidth: 2.25)
            Circle()
                .inset(by: 1.1)
                .trim(from: 0, to: share ?? 0)
                .stroke(.tint.opacity(0.92), style: StrokeStyle(lineWidth: 2.25, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .opacity(isNear ? 1 : 0)
        .animation(.easeOut(duration: 0.18), value: share)
        .animation(.easeOut(duration: 0.18), value: isNear)
        .allowsHitTesting(false)
    }
}
