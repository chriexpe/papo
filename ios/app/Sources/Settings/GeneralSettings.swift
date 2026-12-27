//! What belongs to no single place of Papo: the language, which iOS keeps for each app, whether a
//! link asks before it opens, and where it does.

import PapoFFI
import PapoModel
import SwiftUI

struct GeneralSettings: View {
    let account: FfiAccountId

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var links = model.links
        SettingsPage(name: SettingsPlace.general.name) {
            Section {
                Button {
                    openURL.openSettings()
                } label: {
                    LabeledContent {
                        HStack(spacing: 8) {
                            Text(verbatim: language)
                            Image(decorative: "external")
                        }
                        .foregroundStyle(Color.papoMuted)
                    } label: {
                        SettingsLabel(.language)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .settingsRow(.language)
            }
            Section("Links") {
                Toggle(isOn: $links.asksFirst) { SettingsLabel(.confirmsLinks) }
                    .settingsRow(.confirmsLinks)
                Toggle(isOn: $links.opensInside) { SettingsLabel(.opensLinksInside) }
                    .settingsRow(.opensLinksInside)
                NavigationLink(value: Page.settings(.trustedDomains, account: account)) {
                    SettingsLabel(Setting.trustedDomains.name, line: trusted)
                }
                .settingsRow(.trustedDomains)
                .accessibilityIdentifier("trusted-domains")
            }
        }
    }

    /// The one that Papo speaks now, as its speakers call it.
    private var language: String {
        let spoken = Bundle.main.preferredLocalizations.first ?? "en"
        let locale = Locale(identifier: spoken)
        return (locale.localizedString(forIdentifier: spoken) ?? spoken).capitalized(with: locale)
    }

    private var trusted: String {
        String(localized: "\(model.links.domains.count) sites open directly")
    }
}
