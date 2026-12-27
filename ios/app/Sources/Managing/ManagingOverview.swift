//! The settings of a server: which one it is, and the way to every page that the account may open.

import PapoModel
import SwiftUI

struct ManagingOverview: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsPage(name: String(localized: "Server settings")) {
            if let face = model.face(of: account.id) {
                Section { ManagedServerCard(face: face).settingsRow() }
            }
            Section {
                ForEach(account.rights.pages, id: \.self) { page in
                    NavigationLink(value: Page.managing(page, account: account.id)) {
                        SettingsLabel(page.name, line: page.line, icon: page.icon)
                    }
                    .settingsRow()
                    .accessibilityIdentifier("managing-page")
                }
            }
        }
    }
}

private struct ManagedServerCard: View {
    let face: ServerFace

    var body: some View {
        HStack(spacing: 14) {
            face.tile(size: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: face.name).font(.headline).lineLimit(2)
                Text(verbatim: line).font(.subheadline).foregroundStyle(Color.papoMuted)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var line: String {
        let access = face.account?.facts.server?.public.map(ServerAccess.init)?.name
        return [access, face.people].compactMap(\.self).joined(separator: " · ")
    }
}

extension ManagingPage {
    var name: String {
        switch self {
        case .general: String(localized: "General")
        case .channels: String(localized: "Channels")
        case .roles: String(localized: "Roles")
        case .people: String(localized: "People")
        case .emoji: String(localized: "Emoji")
        case .webhooks: String(localized: "Webhooks")
        case .auditLog: String(localized: "Audit log")
        }
    }

    fileprivate var line: String {
        switch self {
        case .general: String(localized: "Name, picture and server access")
        case .channels: String(localized: "Channels and categories")
        case .roles: String(localized: "Colours, permissions and who has them")
        case .people: String(localized: "Who is on the server and who is banned")
        case .emoji: String(localized: "Add and delete the server’s own")
        case .webhooks: String(localized: "Posting from other apps")
        case .auditLog: String(localized: "Who did what")
        }
    }

    fileprivate var icon: String {
        switch self {
        case .general: "gear"
        case .channels: "hash"
        case .roles: "shield"
        case .people: "members"
        case .emoji: "smile"
        case .webhooks: "link"
        case .auditLog: "history"
        }
    }
}
