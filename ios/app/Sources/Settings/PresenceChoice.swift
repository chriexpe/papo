//! Whether you are available, away or busy, under the card of `YouPage`.

import PapoModel
import SwiftUI

struct PresenceChoice: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var saving = ProfileSaving()

    var body: some View {
        ProfileRow(part: .presence, saving: saving, account: account) {
            Group {
                // The words of Apple's control beside each other grow no further than this.
                if textSize.isAccessibilitySize {
                    choice.pickerStyle(.menu)
                } else {
                    choice.pickerStyle(.segmented)
                }
            }
            .overlay {
                if account.ownProfile.isChanging(.presence) {
                    ProgressView().accessibilityLabel("Saving…")
                }
            }
        }
        .onAppear { saving.appear() }
        .onDisappear { saving.disappear() }
    }

    private var choice: some View {
        Picker(selection: presence) {
            ForEach(OwnPresence.allCases, id: \.self) { presence in
                Text(verbatim: presence.name).tag(presence)
            }
        } label: {
            Text(verbatim: Setting.presence.name)
        }
        .accessibilityIdentifier("presence")
    }

    /// Stays as the server has it until that took the new one.
    private var presence: Binding<OwnPresence> {
        Binding(
            get: { account.ownProfile.presence },
            set: { saving.save(.presence($0), of: account, in: model) })
    }
}
