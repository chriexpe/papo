//! The background colour: the disc on which it is picked, ready-made ones, and how much of it reaches
//! the screens.

import PapoFFI
import PapoModel
import SwiftUI

struct BackgroundSettings: View {
    @Environment(AppModel.self) private var model
    @State private var disc = BackgroundDisc(defaultBackground())

    var body: some View {
        SettingsPage(name: SettingsPlace.background.name) {
            Section {
                VStack(spacing: 14) {
                    BackgroundField(disc: $disc)
                    tools
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .settingsRow()
            }
            Section("Ready-made") {
                PresetStrip(chosen: matchingPreset(background: disc.background)) { preset in
                    disc = BackgroundDisc(presetBackground(preset: preset))
                }
                .listRowInsets(EdgeInsets())
                .settingsRow()
            }
            Section("Colour strength") {
                Slider(value: $disc.strength, in: 0...1) {
                    Text("Colour strength")
                }
                .disabled(!disc.mayRemove)
                .settingsRow()
            }
        }
        .onAppear { disc = BackgroundDisc(model.settings.appearance.background) }
        .onChange(of: disc.background) { _, background in
            model.settings.appearance.background = background
        }
    }

    private var tools: some View {
        HStack(spacing: 8) {
            IconButton("plus", "Add a colour") { disc.add() }.disabled(!disc.mayAdd)
            IconButton("trash", "Remove the selected colour") { disc.remove() }
                .disabled(!disc.mayRemove)
            IconButton("shuffle", "Arrange the colours in harmony") { disc.harmonise() }
                .disabled(!disc.mayRemove)
        }
        .buttonStyle(.borderless)
    }
}

/// The ready-made backgrounds in a row that goes on past the edge.
private struct PresetStrip: View {
    let chosen: FfiBackgroundPreset?
    let choose: (FfiBackgroundPreset) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(backgroundPresets(), id: \.self) { preset in button(preset) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }

    private func button(_ preset: FfiBackgroundPreset) -> some View {
        let colours = presetBackground(preset: preset).colours.map {
            Color(backgroundSwatch(colour: $0))
        }
        return Button {
            choose(preset)
        } label: {
            VStack(spacing: 2) {
                Swatch(
                    colours: colours.isEmpty ? [.papoMuted] : colours, isChosen: preset == chosen)
                Text(verbatim: preset.name)
                    .font(.caption)
                    .foregroundStyle(preset == chosen ? .primary : Color.papoMuted)
                    .lineLimit(1)
            }
            .frame(minWidth: 64)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(preset == chosen ? .isSelected : [])
        .accessibilityIdentifier("background-preset")
    }
}
