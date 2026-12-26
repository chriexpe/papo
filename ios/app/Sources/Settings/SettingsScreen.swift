//! One page of the settings, for as long as the account that it was opened with is open.

import PapoFFI
import PapoModel
import SwiftUI

struct SettingsScreen: View {
    let place: SettingsPlace
    let account: FfiAccountId
    /// The row that the search leads to.
    let sought: Setting?

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let account = model.open[account] {
                // An account that signs in again is another one, with another session.
                page(account)
                    .environment(\.soughtSetting, sought)
                    .id(ObjectIdentifier(account))
            } else {
                WithoutAccount(account: account, ground: .sidebar)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    @ViewBuilder private func page(_ account: OpenAccount) -> some View {
        switch place {
        case .you: YouPage(account: account)
        case .privacy: PrivacySettings(account: account)
        case .blockedPeople: BlockedPeopleSettings(account: account)
        case .sessions: SessionSettings(account: account)
        case .profile: ProfileSettings(account: account)
        case .conversations: ConversationSettings(account: account)
        case .voice: VoiceSettingsPage(model: model)
        case .general: GeneralSettings(account: account.id)
        case .trustedDomains: TrustedDomains()
        case .diagnostics: DiagnosticsPage(account: account, client: model.client)
        case .appearance: AppearanceSettings(account: account.id)
        case .background: BackgroundSettings()
        case .highlights: HighlightSettings()
        }
    }
}
