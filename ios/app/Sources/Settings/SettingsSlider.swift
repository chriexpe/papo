//! A row of the settings with a number that is dragged along a line, and what it is now beside its name.

import SwiftUI

struct SettingsSlider<Value: BinaryInteger>: View {
    let setting: Setting
    @Binding var value: Value
    let range: ClosedRange<Value>
    /// iOS would draw a mark for each if the slider knew of them.
    let step: Value
    /// The number with its unit, in the person's language.
    let says: (Value) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                Text(verbatim: says(value)).monospacedDigit()
            } label: {
                SettingsLabel(setting)
            }
            .accessibilityHidden(true)
            Slider(value: dragged, in: Double(range.lowerBound)...Double(range.upperBound)) {
                Text(verbatim: setting.name)
            }
            .accessibilityValue(Text(verbatim: says(value)))
            .accessibilityHint(Text(verbatim: setting.line ?? ""))
            .accessibilityIdentifier("setting-slider")
        }
        .settingsRow(setting)
    }

    private var dragged: Binding<Double> {
        Binding {
            Double(value)
        } set: {
            let next = Value(($0 / Double(step)).rounded()) * step
            // It says so for every point that the finger moves, and each change is stored.
            if next != value { value = next }
        }
    }
}
