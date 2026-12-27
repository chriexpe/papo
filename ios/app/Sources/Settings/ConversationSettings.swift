//! The settings of the conversations: what writing does, what shows while one is read, and what is made
//! of the media and the links in it.

import PapoModel
import SwiftUI

struct ConversationSettings: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(name: SettingsPlace.conversations.name) {
            Section("When writing") {
                Toggle(isOn: $settings.sendsOnReturn) { SettingsLabel(.sendsOnReturn) }
                    .settingsRow(.sendsOnReturn)
                Toggle(isOn: $settings.offersVoiceMessages) { SettingsLabel(.voiceMessages) }
                    .settingsRow(.voiceMessages)
                Toggle(isOn: $settings.separatesGifButton) { SettingsLabel(.separatesGifButton) }
                    .settingsRow(.separatesGifButton)
                ReplyMentionRow(account: account).settingsRow(.mentionsWhenReplying)
            }
            Section("In the conversation") {
                Toggle(isOn: $settings.opensAtNewest) { SettingsLabel(.opensAtNewest) }
                    .settingsRow(.opensAtNewest)
                Toggle(isOn: $settings.messages.showsTimes) { SettingsLabel(.showsTimes) }
                    .settingsRow(.showsTimes)
                Toggle(isOn: $settings.messages.showsAvatars) { SettingsLabel(.showsAvatars) }
                    .settingsRow(.showsAvatars)
                Toggle(isOn: $settings.showsHourglass) { SettingsLabel(.showsHourglass) }
                    .settingsRow(.showsHourglass)
                Toggle(isOn: $settings.showsDescription) { SettingsLabel(.showsDescription) }
                    .settingsRow(.showsDescription)
            }
            Section("Media") {
                Toggle(isOn: $settings.animatesPictures) { SettingsLabel(.animatesPictures) }
                    .settingsRow(.animatesPictures)
                SettingsChoice(setting: .compactsVideos, value: $settings.compactsVideos) {
                    $0.name
                }
                SettingsChoice(setting: .videoSpace, value: $settings.videoSpace) { $0.name }
                SettingsChoice(setting: .cardLinks, value: $settings.cardLinks) { $0.name }
            }
        }
    }
}

extension CompactVideos {
    fileprivate var name: String {
        switch self {
        case .off: String(localized: "Off")
        case .keepQuality: String(localized: "Keep quality")
        case .smallerFile: String(localized: "Smaller file")
        }
    }
}

extension VideoSpace {
    fileprivate var name: String {
        switch self {
        case .none: String(localized: "Off")
        case .quarter, .half, .whole: Int64(bytes).formatted(.byteCount(style: .memory))
        }
    }
}

extension CardLinks {
    fileprivate var name: String {
        switch self {
        case .whole: String(localized: "Whole")
        case .oneLine: String(localized: "One line")
        case .inCard: String(localized: "In the card")
        }
    }
}
