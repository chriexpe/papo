//! A row of the settings with one choice among a few, which are in a menu on the row itself.

import SwiftUI

struct SettingsChoice<Value: Hashable>: View {
    let setting: Setting
    @Binding var value: Value
    let choices: [Value]
    /// What the menu calls each of them, in the person's language.
    let name: (Value) -> String

    var body: some View {
        Picker(selection: $value) {
            ForEach(choices, id: \.self) { choice in
                Text(verbatim: name(choice)).tag(choice)
            }
        } label: {
            SettingsLabel(setting)
        }
        .pickerStyle(.menu)
        .settingsRow(setting)
    }
}

extension SettingsChoice where Value: CaseIterable, Value.AllCases == [Value] {
    /// All that there are.
    init(setting: Setting, value: Binding<Value>, name: @escaping (Value) -> String) {
        self.init(setting: setting, value: value, choices: Value.allCases, name: name)
    }
}
