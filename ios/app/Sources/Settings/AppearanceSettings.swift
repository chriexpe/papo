//! The settings of how Papo looks: the theme, its colours, and how close messages are.

import PapoFFI
import PapoModel
import SwiftUI

struct AppearanceSettings: View {
    let account: FfiAccountId

    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(name: SettingsPlace.appearance.name) {
            Section {
                SampleConversation()
                    .listRowInsets(EdgeInsets())
                    .settingsRow()
            }
            Section("Colour") {
                theme($settings.appearance)
                accent($settings.appearance.accent)
                NavigationLink(value: Page.settings(.background, account: account)) {
                    SettingsLabel(
                        SettingsPlace.background.name, line: settings.appearance.background.name)
                }
                .settingsRow(.background)
                NavigationLink(value: Page.settings(.highlights, account: account)) {
                    SettingsLabel(.highlights)
                }
                .settingsRow(.highlights)
            }
            Section("Messages") {
                Picker(selection: $settings.messages.spacing) {
                    ForEach(MessageLook.Spacing.allCases, id: \.self) { spacing in
                        Text(verbatim: spacing.name).tag(spacing)
                    }
                } label: {
                    SettingsLabel(.messageSpacing)
                }
                .settingsRow(.messageSpacing)
                Toggle(isOn: $settings.messages.groupsMessages) { SettingsLabel(.groupsMessages) }
                    .settingsRow(.groupsMessages)
                TextSizeRow(steps: $settings.textSizeSteps).settingsRow(.textSize)
            }
        }
        .pickerStyle(.menu)
    }

    /// Following the iPhone takes a theme for the day and one for the night.
    @ViewBuilder private func theme(_ appearance: Binding<Appearance>) -> some View {
        Picker(selection: appearance.theme) {
            Text("Follow the system").tag(FfiTheme?.none)
            Divider()
            ForEach(FfiTheme.darkOnes + FfiTheme.lightOnes, id: \.self) { theme in
                Text(verbatim: theme.name).tag(FfiTheme?.some(theme))
            }
        } label: {
            SettingsLabel(.theme)
        }
        .settingsRow(.theme)
        if appearance.wrappedValue.theme == nil {
            themes("While it’s light", FfiTheme.lightOnes, appearance.byDay)
            themes("While it’s dark", FfiTheme.darkOnes, appearance.byNight)
        }
    }

    private func themes(
        _ name: LocalizedStringKey, _ themes: [FfiTheme], _ chosen: Binding<FfiTheme>
    ) -> some View {
        Picker(name, selection: chosen) {
            ForEach(themes, id: \.self) { Text(verbatim: $0.name).tag($0) }
        }
        .settingsRow()
    }

    private func accent(_ chosen: Binding<FfiAccent>) -> some View {
        let theme = model.settings.appearance.theme(inTheDark: scheme == .dark)
        return VStack(alignment: .leading, spacing: 4) {
            SettingsLabel(Setting.accent.name, line: chosen.wrappedValue.name)
                .accessibilityHidden(true)
            Swatches(
                choices: FfiAccent.all.map {
                    .init(
                        id: $0, name: $0.name,
                        colour: Color(accentSwatch(accent: $0, theme: theme)))
                }, chosen: chosen)
        }
        .settingsRow(.accent)
    }
}

/// Larger or smaller than what is set on the iPhone, which is in the middle.
private struct TextSizeRow: View {
    @Binding var steps: Int

    var body: some View {
        let most = Double(DeviceSettings.mostTextSizeSteps)
        VStack(alignment: .leading, spacing: 4) {
            SettingsLabel(Setting.textSize.name, line: spoken).accessibilityHidden(true)
            Slider(
                value: Binding(get: { Double(steps) }, set: { steps = Int($0.rounded()) }),
                in: -most...most, step: 1
            ) {
                Text(verbatim: Setting.textSize.name)
            } minimumValueLabel: {
                Text(verbatim: "A").font(.footnote)
            } maximumValueLabel: {
                Text(verbatim: "A").font(.title2)
            }
            .accessibilityValue(Text(verbatim: spoken))
            .accessibilityIdentifier("text-size")
        }
    }

    private var spoken: String {
        steps == 0
            ? String(localized: "As set on the iPhone")
            : steps.formatted(.number.sign(strategy: .always()))
    }
}
