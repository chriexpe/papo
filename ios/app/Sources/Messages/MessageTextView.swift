//! A message's text, block under block. Which spoilers were revealed is forgotten with the row.

import PapoModel
import SwiftUI

struct MessageTextView: View {
    let text: MessageText
    let names: MentionNames
    let account: OpenAccount
    /// Whether a tap on a person's name is listened to, by `peopleInText`.
    var leadsToPeople = false

    @State private var revealed: Set<Int> = []

    var body: some View {
        MessageBlocks(
            blocks: text.blocks,
            style: MessageTextStyle(
                names: names, account: account, isLarge: text.isLargeEmoji,
                leadsToPeople: leadsToPeople),
            revealed: $revealed
        )
        // An edited message may hide something else.
        .onChange(of: text) { revealed = [] }
    }
}

/// What every block of one message needs to be drawn.
struct MessageTextStyle {
    let names: MentionNames
    let account: OpenAccount
    /// Whether its emoji show large.
    let isLarge: Bool
    var leadsToPeople = false
}

/// Quotes and list items have blocks of their own, which is why this is a type that can hold itself.
struct MessageBlocks: View {
    let blocks: [MessageText.Block]
    let style: MessageTextStyle
    @Binding var revealed: Set<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(block)
            }
        }
    }

    @ViewBuilder private func view(_ block: MessageText.Block) -> some View {
        switch block {
        case .paragraph(let runs):
            paragraph(runs)
        case .oneLine(let runs):
            paragraph(runs).lineLimit(1)
        case .heading(let level, let runs):
            paragraph(runs)
                .font(Self.headingFont(level))
                .padding(.vertical, 2)
                .accessibilityAddTraits(.isHeader)
        case .quote(let inner):
            MessageBlocks(blocks: inner, style: style, revealed: $revealed)
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    Capsule().fill(Color.papoMuted.opacity(0.6)).frame(width: 3)
                }
        case .list(let items):
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    listItem(item)
                }
            }
        case .code(let language, let code):
            CodeBlock(language: language, code: code)
        case .rule:
            Divider().padding(.vertical, 6).accessibilityHidden(true)
        case .table(let header, let rows):
            MessageTable(header: header, rows: rows, style: style, revealed: $revealed)
        case .blankLine:
            Text(verbatim: " ").accessibilityHidden(true)
        }
    }

    private func paragraph(_ runs: [MessageText.Run]) -> some View {
        MessageParagraph(runs: runs, style: style, revealed: $revealed)
    }

    private func listItem(_ item: MessageText.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: item.marker.sign)
                .monospacedDigit()
                .foregroundStyle(Color.papoMuted)
                .fixedSize()
                .accessibilityLabel(spoken(item.marker))
            MessageBlocks(blocks: item.blocks, style: style, revealed: $revealed)
        }
        .padding(.leading, 4)
    }

    private func spoken(_ marker: MessageText.Marker) -> Text {
        switch marker {
        case .bullet, .number: Text(verbatim: marker.sign)
        case .task(true): Text("Task done")
        case .task(false): Text("Task to do")
        }
    }

    private static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .title2.bold()
        case 2: .title3.bold()
        case 3: .body.bold()
        default: .subheadline.bold()
        }
    }
}
