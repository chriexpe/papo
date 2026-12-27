//! The row in which a role or a card gets its colour: none, one of those that are offered, or any other.

import PapoFFI
import PapoModel
import SwiftUI

struct ColourField: View {
    /// Nil for none.
    let colour: FfiRgb?
    let isChanging: Bool
    let save: (FfiRgb?) -> Void

    @State private var picking = ColourPicking()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("Colour")
                Spacer(minLength: 0)
                if isChanging { ProgressView().accessibilityLabel("Saving…") }
            }
            .frame(minHeight: 24)
            strip
        }
        .picksColour(with: picking, picked: choose)
    }

    private var preset: RoleColour? { colour.flatMap(RoleColour.init) }

    private func choose(_ chosen: FfiRgb?) {
        if chosen != colour { save(chosen) }
    }

    private var strip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                button(String(localized: "No colour"), isChosen: colour == nil) {
                    choose(nil)
                } swatch: {
                    NoColourSwatch(isChosen: colour == nil)
                }
                ForEach(RoleColour.allCases, id: \.self) { choice in
                    button(choice.name, isChosen: choice == preset) {
                        choose(choice.rgb)
                    } swatch: {
                        Swatch(colours: [Color(choice.rgb)], isChosen: choice == preset)
                    }
                }
                custom
            }
        }
        .scrollIndicators(.hidden)
    }

    /// In the role's colour when that is none of the others.
    private var custom: some View {
        let own = preset == nil ? colour : nil
        return button(String(localized: "Custom colour"), isChosen: own != nil) {
            picking.open(with: colour)
        } swatch: {
            Swatch(
                colours: own.map { [Color($0)] } ?? [.red, .yellow, .green, .blue, .purple],
                isChosen: own != nil)
        }
        .accessibilityValue(Text(verbatim: own?.hex ?? ""))
    }

    private func button(
        _ name: String, isChosen: Bool, act: @escaping () -> Void,
        @ViewBuilder swatch: () -> some View
    ) -> some View {
        Button(action: act) {
            swatch().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        // As the buttons of a row in a list they would all answer to the whole row.
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("role-colour")
    }
}

/// An empty circle that is struck through.
private struct NoColourSwatch: View {
    let isChosen: Bool

    var body: some View {
        Swatch(colours: [.clear], isChosen: isChosen)
            .overlay {
                Image(decorative: "block")
                    .resizable()
                    .frame(width: 28, height: 28)
                    .foregroundStyle(Color.papoMuted)
            }
    }
}
