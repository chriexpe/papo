//! You and the app's settings, and a server's settings, as pages.

import SwiftUI

/// Behind your picture: who you are here, then every setting.
struct YouPage: View {
    @Environment(LookModel.self) private var model
    @State private var query = ""

    var body: some View {
        @Bindable var model = model
        SettingsPage(name: "You") {
            if query.isEmpty {
                Section {
                    PersonCard(person: .rowan, line: Person.rowan.handle)
                    Picker("Status", selection: $model.presence) {
                        ForEach(Presence.choices) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.papoRow)
            }
            Section { SearchField(prompt: "Search settings", text: $query) }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            group("Account on Night Kitchen", account)
            group("App", app)
            if !(account + app).contains(where: { $0.matches(query) }) {
                Text("No matching settings")
                    .foregroundStyle(Color.papoMuted)
                    .listRowBackground(Color.clear)
            }
        }
    }

    private let account = [
        SettingsEntry("Profile", "Photo, nickname, status", "user"),
        SettingsEntry("Privacy and security", "Blocked people, sessions and password", "shield"),
    ]

    private var app: [SettingsEntry] {
        [
            SettingsEntry("Appearance", model.theme.rawValue, "palette", page: .appearance),
            SettingsEntry("Conversations", "Times, avatars and media", "chat"),
            SettingsEntry("Notifications", "Messages and mentions", "bell"),
            SettingsEntry("Voice and video", "Microphone, speaker and calls", "mic"),
            SettingsEntry("General", "Language and links", "globe"),
            SettingsEntry("Diagnostics", "Connection and app info", "pulse"),
        ]
    }

    @ViewBuilder private func group(_ name: String, _ entries: [SettingsEntry]) -> some View {
        let matching = entries.filter { $0.matches(query) }
        if !matching.isEmpty {
            Section(name) {
                ForEach(matching) { SettingsRow(entry: $0) }
            }
            .listRowBackground(Color.papoRow)
        }
    }
}

struct AppearancePage: View {
    @Environment(LookModel.self) private var model
    @State private var spacing = "Normal"

    var body: some View {
        @Bindable var model = model
        SettingsPage(name: "Appearance") {
            Section("Colour") {
                Picker("Theme", selection: $model.theme) {
                    ForEach(Theme.allCases) { Text($0.rawValue).tag($0) }
                }
                LabeledContent("Accent colour", value: "Blue")
                LabeledContent("Background colour", value: "Neutral")
            }
            .listRowBackground(Color.papoRow)
            Section("Messages") {
                Picker("Message spacing", selection: $spacing) {
                    ForEach(["Extra compact", "Compact", "Normal", "Roomy"], id: \.self) {
                        Text($0)
                    }
                }
            }
            .listRowBackground(Color.papoRow)
        }
    }
}

struct ServerSettingsPage: View {
    let server: Server

    var body: some View {
        SettingsPage(name: "Server settings") {
            Section {
                HStack(spacing: 14) {
                    Picture(server, size: 48)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(server.name).font(.title3.weight(.semibold))
                        Text(server.people).font(.subheadline).foregroundStyle(Color.papoMuted)
                    }
                }
            }
            .listRowBackground(Color.papoRow)
            Section {
                ForEach(Self.entries) { SettingsRow(entry: $0) }
            }
            .listRowBackground(Color.papoRow)
        }
    }

    private static let entries = [
        SettingsEntry("General", "Name, picture and server access", "gear"),
        SettingsEntry("Channels", "7 channels and categories", "hash"),
        SettingsEntry("Roles", "Three roles", "shield"),
        SettingsEntry("People", "Access and moderation", "members"),
        SettingsEntry("Emoji", "12 emoji", "smile"),
        SettingsEntry("Webhooks", "Messages from other services", "link"),
        SettingsEntry("Audit log", "Who changed what", "history"),
    ]
}

private struct SettingsEntry: Identifiable {
    let name: String
    let line: String
    let icon: String
    /// Only the pages that the demo draws can be opened.
    let page: Page?

    var id: String { name }

    init(_ name: String, _ line: String, _ icon: String, page: Page? = nil) {
        self.name = name
        self.line = line
        self.icon = icon
        self.page = page
    }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || name.localizedCaseInsensitiveContains(query)
            || line.localizedCaseInsensitiveContains(query)
    }
}

private struct SettingsRow: View {
    let entry: SettingsEntry

    var body: some View {
        if let page = entry.page {
            NavigationLink(value: page) { label }
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: 14) {
            Image(decorative: entry.icon).foregroundStyle(Color.papoMuted)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.name)
                Text(entry.line).font(.subheadline).foregroundStyle(Color.papoMuted)
            }
        }
    }
}
