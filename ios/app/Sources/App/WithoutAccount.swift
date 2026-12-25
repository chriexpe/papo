//! What a page of an account shows while that account is not open.

import PapoFFI
import PapoModel
import SwiftUI

/// Says why there is no page. Signing in again is done in Chats.
struct WithoutAccount: View {
    let account: FfiAccountId
    let ground: ScreenGround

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
        .screenGround(ground)
        .task {
            // Kept when the person comes back from another place: a new one knows of no earlier try.
            let standing = standing ?? AccountStanding(client: model.client, account: account)
            self.standing = standing
            await model.keepFollowing { try await standing.follow() }
        }
    }
}
