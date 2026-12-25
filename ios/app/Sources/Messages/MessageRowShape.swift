//! How a message lies in its row, as the person chose it: its author's picture beside what it says, the
//! room around both, and the ground of a message that concerns the reader.

import PapoModel
import SwiftUI

struct MessageRowShape<Picture: View, Words: View>: View {
    let continuesGroup: Bool
    let highlight: MessageRow.Highlight?
    /// Whether it shows without the messages above it, and so without the gap to them.
    let isAlone: Bool
    @ViewBuilder let picture: Picture
    @ViewBuilder let words: Words

    var body: some View {
        let look = Look.drawn.messages
        HStack(alignment: .top, spacing: 12) {
            if look.hasAvatars {
                if continuesGroup {
                    Color.clear.frame(width: 44, height: 1)
                } else {
                    picture
                }
            }
            VStack(alignment: .leading, spacing: 4) { words }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, highlight == nil ? look.rowPadding : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            highlight?.colour ?? .clear, in: .rect(cornerRadius: 18, style: .continuous)
        )
        .padding(.horizontal, 4)
        .padding(.top, continuesGroup || isAlone ? 0 : look.gapAboveGroup)
    }
}

extension MessageRow.Highlight {
    fileprivate var colour: Color {
        switch self {
        case .mention: .papoMention
        case .everyone: .papoEveryone
        case .reply: .papoReply
        }
    }
}
