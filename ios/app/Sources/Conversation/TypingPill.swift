//! The pill over the field that says who is typing. It lies on the messages without moving them, and
//! lets touches through to them. VoiceOver finds it there and never announces it.

import PapoModel
import SwiftUI

extension View {
    /// Shows it above a composer's field, from where that begins. Nil when there is nothing to say.
    func typingPill(_ line: TypingLine?) -> some View {
        overlay(alignment: .topLeading) {
            ZStack {
                if let line { TypingPill(line: line).transition(.opacity) }
            }
            .animation(.smooth(duration: 0.25), value: line)
            // Not under the buttons at the end of the messages.
            .padding(.trailing, 60)
            .alignmentGuide(.top) { $0[.bottom] + 6 }
        }
    }
}

private struct TypingPill: View {
    let line: TypingLine

    var body: some View {
        words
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

    private var words: Text {
        switch line {
        case .phrase(let name, let phrase): Text(verbatim: "\(name) \(phrase)")
        case .one(let name): Text("\(name) is typing…")
        case .several(let names): Text("\(names) are typing…")
        }
    }
}
