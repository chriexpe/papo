//! A person in a list of the settings, with what can be done about them at the end of the row.

import PapoFFI
import PapoModel
import SwiftUI

struct PersonActionRow<Action: View>: View {
    let person: FfiMemberItem
    let account: OpenAccount
    /// For the tests.
    let identifier: String
    /// Opens their profile, where the row does that.
    var open: (() -> Void)?
    @ViewBuilder let action: Action

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Very large text leaves no room for a name and a button beside each other.
        let layout =
            textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if let open {
                Button(action: open) { face.foregroundStyle(.primary) }
                    .accessibilityHint("Opens the profile")
                    .accessibilityIdentifier(identifier)
            } else {
                face
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier(identifier)
            }
            action
        }
        // As the only buttons of a row in a list they would answer to the whole row.
        .buttonStyle(.borderless)
    }

    private var face: some View {
        HStack(spacing: 12) {
            Tile(
                name: person.shownName, size: 36, picture: .userAvatar(user: person.id),
                account: account)
            SettingsLabel(person.shownName, line: person.username.map { "@" + $0 })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

extension FfiMemberItem {
    var shownName: String {
        displayName(nickname: nickname, username: username) ?? String(localized: "Someone")
    }
}
