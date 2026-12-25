//! The colours behind the messages that concern the reader.

import PapoFFI
import PapoModel
import SwiftUI

struct HighlightSettings: View {
    /// In degrees, as the desktop offers them, with the one that messages to everyone start with.
    private static let hues: [Float] = [
        75, 25, 52, 152, 196, 256, defaultHighlightHues().everyoneDegrees, 320,
    ]

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var settings = model.settings
        let everyone = Text(verbatim: MentionNames.everyone).asMention
        SettingsPage(name: SettingsPlace.highlights.name) {
            kind(
                "Mentions", Text("\(Text("@you").asMention), have you seen this?"), .mention,
                $settings.appearance.highlightHues.mentionDegrees)
            kind(
                "Everyone", Text("\(everyone) Keep the old screenshots."), .everyone,
                $settings.appearance.highlightHues.everyoneDegrees)
            kind(
                "Replies", Text("That’s the whole point."), .reply,
                $settings.appearance.highlightHues.replyDegrees)
        }
    }

    private func kind(
        _ name: LocalizedStringKey, _ words: Text, _ highlight: MessageRow.Highlight,
        _ hue: Binding<Float>
    ) -> some View {
        let theme = model.settings.appearance.theme(inTheDark: scheme == .dark)
        return Section(name) {
            SampleMessage(author: "Nando", words: words, highlight: highlight, isFirst: true)
                .padding(.vertical, 8)
                .background(Color.papoContent)
                .listRowInsets(EdgeInsets())
                .settingsRow()
            Swatches(
                choices: Self.hues.map {
                    .init(
                        id: $0, name: String(localized: "Hue \(Int($0))°"),
                        colour: Color(hueSwatch(hueDegrees: $0, theme: theme)))
                }, chosen: hue
            )
            .settingsRow()
        }
    }
}
