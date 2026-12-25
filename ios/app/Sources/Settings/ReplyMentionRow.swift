//! "Mention when replying", the one row of its page that belongs to the account: the server keeps it for
//! all of the account's devices, so it changes only when the server took it.

import PapoModel
import SwiftUI

struct ReplyMentionRow: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model

    private var setting: ReplyDefault { account.replyDefault }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if setting.isKnown {
                Toggle(isOn: isOn) { label }.disabled(setting.changingTo != nil)
            } else {
                HStack(spacing: 12) {
                    label
                    Spacer(minLength: 0)
                    AwaitedValue(trouble: account.facts.connection.trouble)
                }
                .accessibilityElement(children: .combine)
            }
            if setting.hasFailed {
                FeedbackLineView(line: FeedbackLine(text: "Couldn’t save this setting."))
            }
        }
    }

    private var label: some View {
        let server = model.serverName(of: account.id) ?? ""
        return SettingsLabel(
            Setting.mentionsWhenReplying.name,
            line: String(
                localized: "New replies start with @ on. Follows your account on \(server)."))
    }

    /// While the server has not answered, the switch stands where it was put and cannot be moved.
    private var isOn: Binding<Bool> {
        Binding {
            setting.changingTo ?? setting.notifiesAuthor
        } set: { notifies in
            Task { await setting.change(to: notifies, by: account.session) }
        }
    }
}

/// In the place of a value that only the server knows and that it has not said yet.
struct AwaitedValue: View {
    let trouble: ConnectionTrouble?

    var body: some View {
        if trouble == .offline {
            Text("Not connected").foregroundStyle(Color.papoMuted)
        } else {
            ProgressView().accessibilityLabel("Loading")
        }
    }
}
