//! What can be done with a server: the menu behind its name in the top pill and its ⋯ in Servers.

import SwiftUI

extension UIMenu {
    static func server(_ server: Server, in model: LookModel) -> UIMenu {
        let everyday = [
            notifications(in: model),
            UIAction(title: "Mark all as read", image: UIImage(named: "check-all")) { _ in },
            accounts,
        ]
        let about = [
            UIAction(
                title: "Server settings", subtitle: "Channels, roles, people",
                image: UIImage(named: "gear")
            ) { _ in model.open(.server(server)) },
            UIAction(
                title: "Copy server address", subtitle: server.address,
                image: UIImage(named: "copy")
            ) { _ in },
        ]
        let removal = UIAction(
            title: "Remove server", image: UIImage(named: "trash"), attributes: .destructive
        ) { _ in }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: everyday),
            UIMenu(options: .displayInline, children: about),
            UIMenu(options: .displayInline, children: [removal]),
        ])
    }

    private static func notifications(in model: LookModel) -> UIMenu {
        UIMenu(
            title: "Notifications", subtitle: model.notifications.rawValue,
            image: UIImage(named: "bell"), options: .singleSelection,
            children: Notifications.allCases.map { choice in
                UIAction(
                    title: choice.rawValue, state: choice == model.notifications ? .on : .off
                ) { _ in model.notifications = choice }
            })
    }

    private static var accounts: UIMenu {
        UIMenu(
            title: "Accounts", subtitle: Person.rowan.name, image: UIImage(named: "switch"),
            children: [
                UIAction(title: Person.rowan.name, subtitle: Person.rowan.handle, state: .on) { _ in
                },
                UIAction(title: "Add account", image: UIImage(named: "plus")) { _ in },
                UIAction(
                    title: "Sign out \(Person.rowan.handle)", image: UIImage(named: "leave-call"),
                    attributes: .destructive
                ) { _ in },
            ])
    }
}
