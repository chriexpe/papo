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
                Section {
                    ProfileCard(
                        userId: account.id.userId, facts: profile.facts, account: account
                    )
                    .bareRow()
                }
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

    @ViewBuilder private var places: some View {
        let server = model.serverName(of: account.id) ?? ""
        Section(String(localized: "Account on \(server)")) {
            link(
                .privacy, line: String(localized: "Blocked people, sessions and password"),
                icon: "shield")
        }
        Section("App") {
            link(
                .conversations, line: String(localized: "What shows while you read"), icon: "chat")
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
            settingMatches(
                query, in: [setting.name, setting.line ?? "", setting.place.name])
        }
        Section {
            if found.isEmpty {
                Text("No settings found").foregroundStyle(Color.papoMuted).bareRow()
            }
            ForEach(found, id: \.self) { setting in
                NavigationLink(
                    value: Page.settings(setting.place, account: account.id, sought: setting)
                ) {
                    SettingsLabel(setting.name, line: setting.place.name)
                }
                .settingsRow()
                .accessibilityIdentifier("found-setting")
            }
        }
    }
}

extension View {
    /// A row that brings its own ground, or needs none.
    fileprivate func bareRow() -> some View {
        listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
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
