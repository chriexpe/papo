//! What the rows about oneself have in common: they wait while the server takes a change, and say
//! under themselves when it did not go through.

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

    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            control.disabled(account.ownProfile.isChanging(part))
            if let failed = saving.failure(of: part),
                !failed.change.isSettled(account.ownProfile, profile)
            {
                FeedbackLineView(
                    line: FeedbackLine(
                        text: failed.problem, action: failed.mayTryAgain ? .tryAgain : nil)
                ) {
                    saving.save(failed.change, of: account, in: model)
                }
                // Without it a tap anywhere on the row of a list would try again.
                .buttonStyle(.borderless)
            }
        }
    }
}

/// What such a row shows of a part: its name, what it says now, and a mark at the end, which gives way
/// to the wait.
struct ProfileRowLabel: View {
    let setting: Setting
    let line: String?
    let icon: String
    let isChanging: Bool

    var body: some View {
        HStack(spacing: 12) {
            SettingsLabel(setting.name, line: line).lineLimit(3)
            Spacer(minLength: 0)
            ZStack {
                if isChanging {
                    ProgressView().accessibilityLabel("Saving…")
                } else {
                    Image(decorative: icon).foregroundStyle(Color.papoMuted)
                }
            }
            .frame(width: 24, height: 24)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
