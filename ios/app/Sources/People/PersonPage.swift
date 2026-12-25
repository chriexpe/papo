//! Someone's profile as a further page of a panel that began with a list of people. It has the way
//! out that the first page has.

import PapoModel
import SwiftUI

struct PersonPage: View {
    let account: OpenAccount
    let userId: String
    /// Whether their direct conversation is under the panel already.
    let isTalking: Bool
    /// Closes the panel. Inside of it `dismiss` leads only one page back.
    let close: () -> Void

    var body: some View {
        ProfilePage(account: account, userId: userId, isTalking: isTalking, close: close)
            .navigationTitle(Text(verbatim: account.people.shownName(of: userId)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    PanelCloseButton(close: close)
                }
            }
    }
}
