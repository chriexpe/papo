//! Behind your picture: who you are on this server, and the way to every page of the settings.

import PapoFFI
import PapoModel
import SwiftUI

struct YouPage: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var profile: PersonProfile
    @State private var query = ""
    @FocusState private var isSearching: Bool

    init(account: OpenAccount) {
        self.account = account
        _profile = State(
            initialValue: PersonProfile(session: account.session, userId: account.id.userId))
    }

    var body: some View {
        SettingsPage(name: SettingsPlace.you.name) {
            if query.isEmpty {
                Section { card.bareRow() }
                Section { PresenceChoice(account: account).settingsRow(.presence) }
            }
            Section {
                PickerSearchField(
                    prompt: "Search settings", query: $query, isFocused: $isSearching,
                    identifier: "settings-search"
                ) { EmptyView() }
                .bareRow()
            }
            if query.isEmpty { places } else { hits }
        }
        .task { await profile.stay() }
    }

    private var card: some View {
        Button {
            model.navigation.open(.settings(.profile, account: account.id))
        } label: {
            ProfileCard(
                userId: account.id.userId, facts: profile.facts, account: account,
                isEditable: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit your profile")
        .accessibilityIdentifier("profile")
    }

    @ViewBuilder private var places: some View {
        let server = model.serverName(of: account.id) ?? ""
        Section(String(localized: "Account on \(server)")) {
            link(
                .privacy, line: String(localized: "Blocked people, sessions and password"),
                icon: "shield")
        }
        Section("App") {
            link(
                .appearance, line: String(localized: "Theme, colours and spacing"), icon: "palette")
            link(
                .conversations, line: String(localized: "Writing, reading, media"), icon: "chat")
            link(
                .voice, line: String(localized: "Microphone, speaker and calls"), icon: "mic")
            link(.general, line: String(localized: "Language, links"), icon: "gear")
            link(
                .diagnostics, line: String(localized: "Connection, cache, version"), icon: "pulse")
        }
    }

    private func link(_ place: SettingsPlace, line: String, icon: String) -> some View {
        NavigationLink(value: Page.settings(place, account: account.id)) {
            SettingsLabel(place.name, line: line, icon: icon)
        }
        .settingsRow()
        .accessibilityIdentifier("settings-place")
    }

    @ViewBuilder private var hits: some View {
        let found = Setting.allCases.filter { setting in
            setting.isShown(in: model)
                && settingMatches(
                    query, in: [setting.name, setting.line ?? "", setting.place.name])
        }
        Section {
            if found.isEmpty {
                Text("No settings found").foregroundStyle(Color.papoMuted).bareRow()
            }
            ForEach(found, id: \.self) { setting in
                hit(setting)
                    .settingsRow()
                    .accessibilityIdentifier("found-setting")
            }
        }
    }

    @ViewBuilder private func hit(_ setting: Setting) -> some View {
        let label = SettingsLabel(setting.name, line: setting.place.name)
        if setting.place == .you {
            // It is on this very page, above the field, as soon as nothing is searched for.
            Button {
                isSearching = false
                query = ""
            } label: {
                label
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(
                value: Page.settings(setting.place, account: account.id, sought: setting)
            ) {
                label
            }
        }
    }
}

/// The way to `YouPage`: your picture.
struct OwnPicture: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.navigation.open(.settings(.you, account: account.id))
        } label: {
            Tile(
                name: account.people.shownName(of: account.id.userId), size: 36,
                picture: .userAvatar(user: account.id.userId), account: account
            )
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("You and settings")
        .accessibilityIdentifier("you")
    }
}
