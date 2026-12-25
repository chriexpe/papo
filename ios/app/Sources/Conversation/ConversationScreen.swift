//! A conversation of one account, for as long as that account is open. It can close under the reader
//! and open again, which starts the page afresh.

import PapoFFI
import PapoModel
import SwiftUI

struct ConversationScreen: View {
    let account: FfiAccountId
    let channelId: String
    /// The one it opens at, or nil for the newest.
    let message: ConversationGoal?

    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let account = model.open[account] {
                // An account that signs in again is another one, with another session.
                ConversationPage(account: account, channelId: channelId, message: message)
                    .id(ObjectIdentifier(account))
            } else {
                WithoutAccount(account: account)
            }
        }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

/// Says why there is no conversation. Signing in again is done in Chats.
private struct WithoutAccount: View {
    let account: FfiAccountId

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var standing: AccountStanding?

    var body: some View {
        ZStack {
            if standing?.needsSignIn == true {
                Notice("Session expired. Sign in again.")
            } else {
                // Refused only while the SDK is asking already.
                Reconnecting { try? model.client.reconnectAccount(account: account) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaBar(edge: .top) {
            TopPill {
                IconButton("chevron-left", "Back") { dismiss() }
                    .accessibilityIdentifier("back")
                    .padding(.horizontal, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .screenColour(.papoContent)
        .task {
            // Kept when the person comes back from another place: a new one knows of no earlier try.
            let standing = standing ?? AccountStanding(client: model.client, account: account)
            self.standing = standing
            await model.keepFollowing { try await standing.follow() }
        }
    }
}
