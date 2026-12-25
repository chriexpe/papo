//! Round samples of colours of which one is chosen, in one row.

import SwiftUI

struct Swatches<Value: Hashable>: View {
    struct Choice: Identifiable {
        let id: Value
        let name: String
        let colour: Color
    }

    let choices: [Choice]
    @Binding var chosen: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(choices) { choice in
                Button {
                    chosen = choice.id
                } label: {
                    Swatch(colours: [choice.colour], isChosen: choice.id == chosen)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: choice.name))
                .accessibilityAddTraits(choice.id == chosen ? .isSelected : [])
                .accessibilityIdentifier("swatch")
            }
        }
    }
}

/// One sample, with a ring around it while it is the chosen one.
struct Swatch: View {
    let colours: [Color]
    let isChosen: Bool

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: colours, startPoint: .top, endPoint: .bottom))
            .frame(width: 28, height: 28)
            .padding(4)
            .overlay { Circle().strokeBorder(.primary, lineWidth: 2).opacity(isChosen ? 1 : 0) }
    }
}
