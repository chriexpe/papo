//! The sections of a panel of all emoji as a row of buttons that go to them. The one on the screen
//! is marked, and the row follows it.

import PapoModel
import SwiftUI

struct EmojiSectionStrip: View {
    let sections: [EmojiSection]
    let current: EmojiSection?
    let server: ServerFace
    let go: (EmojiSection) -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(sections, id: \.self) { section in button(section) }
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: current) {
                guard let current else { return }
                withAnimation(.smooth(duration: 0.25)) { reader.scrollTo(current) }
            }
        }
        .frame(height: 44)
    }

    private func button(_ section: EmojiSection) -> some View {
        let isCurrent = section == current
        return Button {
            go(section)
        } label: {
            icon(of: section)
                .foregroundStyle(isCurrent ? Color.papoLink : .papoMuted)
                .frame(width: 36, height: 36)
                .background(
                    isCurrent ? Color.papoSelected : .clear,
                    in: .rect(cornerRadius: 11, style: .continuous)
                )
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: section.name(on: server) ?? ""))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("emoji-section")
    }

    @ViewBuilder private func icon(of section: EmojiSection) -> some View {
        if let icon = section.icon {
            Image(icon).resizable().frame(width: 20, height: 20)
        } else {
            server.tile(size: 20)
        }
    }
}
