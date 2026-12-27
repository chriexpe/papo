//! What a server is called, its picture, and who may join it.

import PapoModel
import SwiftUI

struct ServerGeneralPage: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var saving = ChangeSaving<ServerChange>()
    @State private var picking = PicturePicking()
    @State private var panel: Panel?

    private enum Panel: Identifiable {
        case name, password, opening

        var id: Self { self }
    }

    var body: some View {
        SettingsPage(name: ManagingPage.general.name) {
            Section {
                row(.name, String(localized: "Server name"), line: name) { panel = .name }
                picture
            }
            Section {
                access
                if account.facts.server?.public == false {
                    Button {
                        panel = .password
                    } label: {
                        SettingsLabel(
                            String(localized: "Server password"),
                            line: String(localized: "Set; changing it signs everyone out"))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("server-password")
                    .settingsRow()
                }
            }
        }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
        .picksPictures(with: picking, for: account)
        .sheet(item: $panel) { panel in view(panel) }
    }

    private var name: String { model.serverName(of: account.id) ?? "" }

    private func save(_ change: ServerChange) { saving.save(change, of: account, in: model) }

    @ViewBuilder private func view(_ panel: Panel) -> some View {
        switch panel {
        case .name:
            NamePanel(
                "Server name", field: "Server name", name: name, limit: .serverName,
                identifier: "server-name"
            ) { save(.name($0)) }
        case .password:
            ServerPasswordPanel(server: name) { save(.closed(password: $0)) }
        case .opening:
            Confirmation(
                question: String(localized: "Make \(name) public?"),
                detail: String(
                    localized: "Removes the password and signs everyone out, you too."),
                action: "Make public"
            ) { save(.open) }
        }
    }

    // MARK: - Rows

    private func row(
        _ part: ServerChange.Part, _ name: String, line: String?, act: @escaping () -> Void
    ) -> some View {
        ChangeRow(part: part, saving: saving, account: account) {
            Button(action: act) {
                ChangeRowLabel(
                    name: name, line: line, icon: "edit",
                    isChanging: account.management.isChanging(part))
            }
            .buttonStyle(.plain)
            // Nobody can change what they have not seen.
            .disabled(account.facts.server == nil)
            .accessibilityIdentifier("server-row-\(part)")
        }
        .disabled(account.management.isChanging(part))
        .settingsRow()
    }

    private var picture: some View {
        ChangeRow(part: .picture, saving: saving, account: account) {
            Menu {
                PictureSources(picking: picking, use: use)
            } label: {
                ChangeRowLabel(
                    name: String(localized: "Server picture"), line: nil, icon: "edit",
                    isChanging: account.management.isChanging(.picture))
            }
            // The words of a menu's button are drawn as a link.
            .tint(.primary)
            .accessibilityIdentifier("server-row-picture")
        }
        .disabled(account.management.isChanging(.picture))
        .settingsRow()
    }

    private var use: PictureUse {
        PictureUse(
            name: String(localized: "Server picture"), shape: 1, cornerRadius: Tile.cornerRadius,
            save: { save(.picture($0.file, $0.crop)) })
    }

    @ViewBuilder private var access: some View {
        let current = account.facts.server?.public.map(ServerAccess.init)
        ChangeRow(part: .access, saving: saving, account: account) {
            Picker(selection: choice(from: current)) {
                ForEach(ServerAccess.allCases, id: \.self) { access in
                    Text(verbatim: access.name).tag(access as ServerAccess?)
                }
            } label: {
                SettingsLabel(String(localized: "Access"), line: current?.line)
            }
            .pickerStyle(.menu)
            .disabled(current == nil)
            .accessibilityIdentifier("server-access")
        }
        .disabled(account.management.isChanging(.access))
        .settingsRow()
    }

    /// Asks first: either way everybody is signed out.
    private func choice(from current: ServerAccess?) -> Binding<ServerAccess?> {
        Binding {
            current
        } set: { chosen in
            guard chosen != current else { return }
            panel = chosen == .open ? .opening : .password
        }
    }
}
