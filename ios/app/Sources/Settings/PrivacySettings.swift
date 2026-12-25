//! What keeps an account to its owner: whom it blocks, and how it is signed in.

import PapoFFI
import PapoModel
import SwiftUI

struct PrivacySettings: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var sheet: ServerSheet?

    var body: some View {
        SettingsPage(name: SettingsPlace.privacy.name) {
            Section("Privacy") {
                link(.blockedPeople, to: .blockedPeople, line: blockedPeople)
            }
            Section("Sign-in") {
                if let saved { signOut(saved) }
            }
        }
        .serverSheet($sheet)
    }

    private var saved: FfiSavedAccount? {
        model.accounts.accounts.first { $0.id == account.id }
    }

    private var blockedPeople: String? {
        let count = account.blocks.members.count
        return count == 0 ? nil : String(localized: "\(count) people")
    }

    private func link(_ setting: Setting, to place: SettingsPlace, line: String?) -> some View {
        NavigationLink(value: Page.settings(place, account: account.id)) {
            SettingsLabel(setting.name, line: line)
        }
        .settingsRow(setting)
        .accessibilityIdentifier("settings-place")
    }

    private func signOut(_ saved: FfiSavedAccount) -> some View {
        Button {
            sheet = .signOut(saved, serverName: model.serverName(of: account.id) ?? "")
        } label: {
            SettingsLabel(
                Setting.signOut.name, line: model.handle(of: saved.username, on: account.id)
            )
            .foregroundStyle(Color.papoDangerText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .settingsRow(.signOut)
        .accessibilityIdentifier("sign-out")
    }
}
