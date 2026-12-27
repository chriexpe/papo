//! How roles, their permissions and what became of changing them are put into words.

import PapoFFI
import PapoModel
import SwiftUI

extension FfiRolePermission {
    var name: String {
        switch self {
        case .manageServer: String(localized: "Manage server")
        case .manageChannels: String(localized: "Manage channels")
        case .manageRoles: String(localized: "Manage roles")
        case .manageWebhooks: String(localized: "Manage webhooks")
        case .banMembers: String(localized: "Ban members")
        case .pinMessage: String(localized: "Pin messages")
        case .everyoneMessage: String(localized: "Mention everyone")
        case .sendAttachment: String(localized: "Send attachments")
        }
    }

    var line: String {
        switch self {
        case .manageServer:
            String(localized: "General, emoji, the audit log, and banning people")
        case .manageChannels:
            String(localized: "Create, edit, order and delete channels, and set who gets in")
        case .manageRoles:
            String(localized: "Create and edit roles, and give or take them")
        case .manageWebhooks:
            String(localized: "Create, edit and revoke webhooks")
        case .banMembers:
            String(localized: "Not checked by this server yet: banning needs Manage server")
        case .pinMessage:
            String(localized: "Pin and unpin messages in the channels they read")
        case .everyoneMessage:
            String(localized: "@everyone notifies the whole server")
        case .sendAttachment:
            String(localized: "Attach files in channels; direct messages don’t need it")
        }
    }
}

extension RoleChange: SavableChange {
    func carryOut(for account: OpenAccount) async throws {
        try await account.roles.carryOut(self)
    }

    var problem: LocalizedStringResource {
        switch self {
        case .create: "Couldn’t create the role."
        case .name: "Couldn’t save the role’s name."
        case .colour: "Couldn’t save the role’s colour."
        case .permission: "Couldn’t save this permission."
        case .delete: "Couldn’t delete the role."
        case .give: "Couldn’t give the role."
        case .take: "Couldn’t take the role."
        }
    }

    func refusal(_ reason: FfiOperationError) -> LocalizedStringResource? {
        reason.isRoleNameTaken ? "A role with this name already exists." : nil
    }
}

extension BanChange: SavableChange {
    var part: String { person }

    func carryOut(for account: OpenAccount) async throws {
        try await account.bans.carryOut(self)
    }

    var problem: LocalizedStringResource {
        isBanned ? "Couldn’t ban this person." : "Couldn’t unban this person."
    }
}
