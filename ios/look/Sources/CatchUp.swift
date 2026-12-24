//! Catching up on skipped messages: which are left, the glow at the edge they lie past, and the two
//! glass buttons above the composer. The hourglass's rim drains as they are read, and it melts into
//! the button below it when none are left.

import SwiftUI

/// The skipped messages still unread, and how near the closest one is past each edge of the screen.
struct CatchUp {
    private(set) var skipped: [Message.ID]
    private(set) var above = 0.0
    private(set) var below = 0.0
    private let count: Int

    init(skipped: [Message.ID]) {
        self.skipped = skipped
        count = skipped.count
    }

    var left: Double { Double(skipped.count) / Double(max(1, count)) }

    /// Messages on screen are read, from either end of the skipped ones towards the middle.
    mutating func saw(_ shown: [Message.ID], in all: [Message.ID]) {
        guard let top = all.firstIndex(where: shown.contains),
            let bottom = all.lastIndex(where: shown.contains)
        else { return }
        while let first = skipped.first, shown.contains(first) { skipped.removeFirst() }
        while let last = skipped.last, shown.contains(last) { skipped.removeLast() }

        let rows = skipped.compactMap(all.firstIndex(of:))
        let reach = max(10, bottom - top + 1)
        above = Self.glow(rowsAway: rows.last { $0 < top }.map { top - 1 - $0 }, reach: reach)
        below = Self.glow(
            rowsAway: rows.first { $0 > bottom }.map { $0 - bottom - 1 }, reach: reach)
    }

    mutating func clear() {
        skipped = []
        above = 0
        below = 0
    }

    private static func glow(rowsAway: Int?, reach: Int) -> Double {
        guard let rowsAway, rowsAway <= reach else { return 0 }
        let nearness = 1 - Double(rowsAway) / Double(reach + 1)
        return nearness * nearness * (3 - 2 * nearness)
    }
}

/// Light at one edge of the screen, behind the glass there, which bends it.
struct Halo: View {
    let edge: VerticalEdge
    let strength: Double

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .accentColor.opacity(0.4), location: 0),
                .init(color: .accentColor.opacity(0.22), location: 0.3),
                .init(color: .accentColor.opacity(0.06), location: 0.7),
                .init(color: .clear, location: 1),
            ],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: 136)
        .frame(maxHeight: .infinity, alignment: edge == .top ? .top : .bottom)
        .ignoresSafeArea()
        .opacity(strength)
        .animation(.easeOut(duration: 0.18), value: strength)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct CatchUpButtons: View {
    let catchUp: CatchUp
    let atNewest: Bool
    let goToOldest: () -> Void
    let goToNewest: () -> Void
    let clear: () -> Void

    @Namespace private var glass

    private var isBehind: Bool { !catchUp.skipped.isEmpty }
    private var clears: Bool { atNewest && isBehind }

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 8) {
                if isBehind {
                    Button(action: goToOldest) {
                        Image("hourglass").frame(width: 48, height: 48).contentShape(.circle)
                    }
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("oldest", in: glass)
                    .overlay { rim }
                    .accessibilityLabel("Go to the oldest unread message")
                }
                if isBehind || !atNewest {
                    Button(action: clears ? clear : goToNewest) {
                        Image(clears ? "check-all" : "arrow-down")
                            .foregroundStyle(
                                clears ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)
                            )
                            .contentTransition(.opacity)
                            .frame(width: 48, height: 48)
                            .contentShape(.circle)
                    }
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("newest", in: glass)
                    .accessibilityLabel(clears ? "Clear the unread messages" : "Latest messages")
                }
            }
        }
        .buttonStyle(.plain)
        .animation(.bouncy(duration: 0.45), value: isBehind)
        .animation(.bouncy(duration: 0.45), value: atNewest)
    }

    /// How many are left, drawn while one of them is near.
    private var rim: some View {
        ZStack {
            Circle().inset(by: 1.1).stroke(.tint.opacity(0.16), lineWidth: 2.25)
            Circle()
                .inset(by: 1.1)
                .trim(from: 0, to: catchUp.left)
                .stroke(.tint.opacity(0.92), style: StrokeStyle(lineWidth: 2.25, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .opacity(catchUp.above > 0 || catchUp.below > 0 ? 1 : 0)
        .animation(.easeOut(duration: 0.18), value: catchUp.left)
        .allowsHitTesting(false)
    }
}
