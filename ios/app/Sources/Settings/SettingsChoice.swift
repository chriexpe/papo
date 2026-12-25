//! A row of the settings with one choice among a few, which are in a menu on the row itself.

import SwiftUI

struct SettingsChoice<Value: Hashable & CaseIterable>: View where Value.AllCases == [Value] {
    let setting: Setting
    @Binding var value: Value
    /// What the menu calls each of them, in the person's language.
    let name: (Value) -> String

    var body: some View {
        Picker(selection: $value) {
            ForEach(Value.allCases, id: \.self) { choice in
                Text(verbatim: name(choice)).tag(choice)
            }
        } label: {
            SettingsLabel(setting)
        }
        .pickerStyle(.menu)
        .settingsRow(setting)
    }
}
