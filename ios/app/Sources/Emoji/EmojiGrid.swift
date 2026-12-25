//! Emoji in rows of eight, each section under its heading. Every row is as high as the next, so
//! `EmojiRows` knows where a section is without any of them being drawn.

import PapoFFI
import PapoModel
import SwiftUI

struct EmojiGrid: View {
    let rows: EmojiRows
    let account: OpenAccount
    let server: ServerFace
    @Binding var position: ScrollPosition
    /// Set to the section at the upper edge.
    @Binding var current: EmojiSection?
    let pick: (FfiReactionEmoji) -> Void
    /// A finger pulled the grid up, or down from its beginning.
    let pulled: ((_ isUp: Bool) -> Void)?

    /// Where the grid was when a finger began to move it.
    @State private var pullStart: CGFloat?
    @State private var motion = EmojiMotion()

    static let rowHeight: CGFloat = 44
    /// Less than this is no pull, only an unsteady finger.
    private static let leastPull: CGFloat = 16

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows.rows) { row in
                    EmojiGridRow(
                        row: row, heading: row.section.name(on: server), account: account,
                        motion: motion, pick: pick
                    )
                    .frame(height: Self.rowHeight)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .scrollPosition($position)
        .scrollDismissesKeyboard(.immediately)
        .onScrollPhaseChange { before, phase, context in
            motion.follow(isScrolling: phase != .idle)
            followPull(from: before, to: phase, at: context.geometry.contentOffset.y)
        }
        .onScrollGeometryChange(for: EmojiSection?.self) { [rows] geometry in
            rows.section(atRow: Int((geometry.contentOffset.y / Self.rowHeight).rounded(.down)))
        } action: { _, section in
            current = section
        }
        .mask { fadingTop }
    }

    private func followPull(from before: ScrollPhase, to phase: ScrollPhase, at place: CGFloat) {
        if phase == .interacting {
            pullStart = pullStart ?? place
        } else if before == .interacting, let start = pullStart {
            pullStart = nil
            if place > start + Self.leastPull { pulled?(true) }
            if start <= 0, place < -Self.leastPull { pulled?(false) }
        }
    }

    /// The rows go out under what stands above them. They do so up to the edge of the screen, or of
    /// the keyboard, below.
    private var fadingTop: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 10)
            Color.black
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

private struct EmojiGridRow: View {
    let row: EmojiRows.Row
    let heading: String?
    let account: OpenAccount
    let motion: EmojiMotion
    let pick: (FfiReactionEmoji) -> Void

    var body: some View {
        if row.emoji.isEmpty {
            Text(verbatim: heading ?? "")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.papoMuted)
                .lineLimit(1)
                // Larger than this it would not fit in its row.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
        } else {
            HStack(spacing: 0) {
                ForEach(row.emoji, id: \.self) { emoji in
                    EmojiCell(emoji: emoji, account: account, motion: motion) { pick(emoji) }
                }
                // The last row keeps its emoji under those above them.
                ForEach(row.emoji.count..<EmojiRows.columns, id: \.self) { _ in Color.clear }
            }
        }
    }
}
