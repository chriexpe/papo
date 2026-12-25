//! The pill over the field that says who is typing. The messages move up to make room for it while the
//! reader is at their end; anywhere else it lies on them, and they stay where they are. It lets touches
//! through. VoiceOver finds it there and never announces it.

import PapoModel
import SwiftUI

extension View {
    /// Shows it above a composer's field, from where that begins. Nil when there is nothing to say.
    /// `movesMessages` is false where the messages, which hang on the composer, are to stay in place:
    /// then the room for the pill is neither made nor taken back.
    func typingPill(_ line: TypingLine?, movesMessages: Bool) -> some View {
        modifier(PillOverField(line: line, movesMessages: movesMessages))
    }
}

private struct PillOverField: ViewModifier {
    let line: TypingLine?
    let movesMessages: Bool

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// As last measured, also while no pill shows.
    @State private var pillHeight: CGFloat = 0
    @State private var room: CGFloat = 0

    private nonisolated static let gap: CGFloat = 6
    private static let motion = Animation.smooth(duration: 0.25)

    private var neededRoom: CGFloat {
        line == nil || pillHeight == 0 ? 0 : pillHeight + Self.gap
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                ZStack {
                    if let line { TypingPill(line: line).transition(.opacity) }
                }
                .animation(Self.motion, value: line)
                // Not under the buttons at the end of the messages.
                .padding(.trailing, 60)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    if height > 0 { pillHeight = height }
                }
                .alignmentGuide(.top) { $0[.bottom] + Self.gap }
            }
            .padding(.top, room)
            .onChange(of: movesMessages ? neededRoom : room, initial: true) { _, room in
                withAnimation(reducesMotion ? nil : Self.motion) { self.room = room }
            }
    }
}

struct TypingPill: View {
    let line: TypingLine

    var body: some View {
        Text(verbatim: line.words)
            .font(.footnote)
            .foregroundStyle(Color.papoMuted)
            // Every name is there, on as many lines as that takes.
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: .rect(cornerRadius: 16, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityIdentifier("typing")
    }
}

extension TypingLine {
    var words: String {
        switch self {
        case .phrase(let name, let phrase): "\(name) \(phrase)"
        case .one(let name): String(localized: "\(name) is typing…")
        case .several(let names): String(localized: "\(names) are typing…")
        }
    }
}
