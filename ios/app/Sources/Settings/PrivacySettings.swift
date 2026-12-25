//! What keeps an account to its owner: whom it blocks, and how it is signed in.

import PapoFFI
import PapoModel
import SwiftUI

struct PrivacySettings: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var sheet: ServerSheet?
    @State private var isChangingPassword = false

    var body: some View {
        @Bindable var settings = model.settings
        SettingsPage(name: SettingsPlace.privacy.name) {
            Section("Privacy") {
                link(.blockedPeople, to: .blockedPeople, line: blockedPeople)
                Toggle(isOn: $settings.anonymizesAttachments) {
                    SettingsLabel(.anonymizesAttachments)
                }
                .settingsRow(.anonymizesAttachments)
            }
            Section("Sign-in") {
                link(.sessions, to: .sessions, line: nil)
                if let saved {
                    changePassword
                    signOut(saved)
                }
            }
        }
        .serverSheet($sheet)
        .sheet(isPresented: $isChangingPassword) {
            PasswordPanel(account: account, username: saved?.username ?? "", server: server)
        }
    }

    private var server: String { model.serverName(of: account.id) ?? "" }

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

    private var changePassword: some View {
        Button {
            isChangingPassword = true
        } label: {
            SettingsLabel(.changePassword).foregroundStyle(.primary)
        }
        .settingsRow(.changePassword)
        .accessibilityIdentifier("change-password")
    }

    private func signOut(_ saved: FfiSavedAccount) -> some View {
        Button {
            sheet = .signOut(saved, serverName: server)
        } label: {
            SettingsLabel(
                Setting.signOut.name, line: model.handle(of: saved.username, on: account.id)
            )
            .foregroundStyle(Color.papoDangerText)
        }
        .settingsRow(.signOut)
        .accessibilityIdentifier("sign-out")
    }
}
