//! A row about oneself, which waits while the server takes a change.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfileRow<Control: View>: View {
    let part: ProfileChange.Part
    let saving: ProfileSaving
    let account: OpenAccount
    /// As it was read last, which can settle what seemed to have failed.
    var profile: FfiProfileItem?
    @ViewBuilder let control: Control

    var body: some View {
        ChangeRow(
            part: part, saving: saving, account: account,
            isSettled: { $0.isSettled(account.ownProfile, profile) },
            control: { control.disabled(account.ownProfile.isChanging(part)) })
    }
}
