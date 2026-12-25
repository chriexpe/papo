//! The settings of the conversations.

import PapoModel
import SwiftUI

struct ConversationSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(name: SettingsPlace.conversations.name) {
            Section("In the conversation") {
                Toggle(isOn: $settings.messages.showsTimes) { SettingsLabel(.showsTimes) }
                    .settingsRow(.showsTimes)
                Toggle(isOn: $settings.messages.showsAvatars) { SettingsLabel(.showsAvatars) }
                    .settingsRow(.showsAvatars)
                Toggle(isOn: $settings.showsHourglass) { SettingsLabel(.showsHourglass) }
                    .settingsRow(.showsHourglass)
            }
        }
    }
}
