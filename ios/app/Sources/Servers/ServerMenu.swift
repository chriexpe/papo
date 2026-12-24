//! What can be done with a server: the menu behind its name in the top pill and its ⋯ in Servers.

import PapoFFI
import PapoModel
import SwiftUI

extension UIMenu {
    /// `show` opens what the menu cannot hold itself.
    static func server(
        _ face: ServerFace, in model: AppModel, show: @escaping (ServerSheet) -> Void
    ) -> UIMenu {
        var everyday: [UIMenuElement] = []
        if let account = face.account {
            everyday.append(
                UIAction(
                    title: String(localized: "Mark all as read"), image: UIImage(named: "check-all")
                ) { _ in model.markAllAsRead(account) })
        }
        if let shown = model.accounts.activeAccount(of: face.server.id) {
            everyday.append(accounts(of: face, shown: shown, in: model, show: show))
        }
        let address = UIAction(
            title: String(localized: "Copy server address"), subtitle: face.server.shortAddress,
            image: UIImage(named: "copy")
        ) { _ in model.copyAddress(of: face.server) }
        let removal = UIAction(
            title: String(localized: "Remove server"), image: UIImage(named: "trash"),
            attributes: .destructive
        ) { _ in show(.remove(face.server, name: face.name)) }
        return UIMenu(
            children: [everyday, [address], [removal]].filter { !$0.isEmpty }.map { group in
                UIMenu(options: .displayInline, children: group)
            })
    }

    private static func accounts(
        of face: ServerFace, shown: FfiSavedAccount, in model: AppModel,
        show: @escaping (ServerSheet) -> Void
    ) -> UIMenu {
        let saved = model.accounts.accounts.filter { $0.id.serverId == face.server.id }
        let choices = saved.map { account in
            UIAction(
                title: account.shownName, subtitle: "@\(account.username)",
                state: account.id == shown.id ? .on : .off
            ) { _ in model.show(account) }
        }
        let addition = UIAction(
            title: String(localized: "Add account"), image: UIImage(named: "plus")
        ) { _ in show(.addAccount(face.server)) }
        let leaving = UIAction(
            title: String(localized: "Sign out @\(shown.username)"),
            image: UIImage(named: "leave-call"), attributes: .destructive
        ) { _ in show(.signOut(shown, serverName: face.name)) }
        return UIMenu(
            title: String(localized: "Accounts"), subtitle: shown.shownName,
            image: UIImage(named: "switch"),
            children: [
                UIMenu(options: .displayInline, children: choices),
                UIMenu(options: .displayInline, children: [addition, leaving]),
            ])
    }
}

extension FfiSavedAccount {
    fileprivate var shownName: String {
        PapoFFI.displayName(nickname: displayName, username: username) ?? username
    }
}
