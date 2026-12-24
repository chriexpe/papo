//! What a conversation says while its server cannot be reached, right under the title.

import PapoModel
import SwiftUI

struct ConnectionPill: View {
    let trouble: ConnectionTrouble
    let retry: () -> Void

    var body: some View {
        // Most connections are back before anyone would have missed them.
        WhenSlow {
            ConnectionBanner(trouble: trouble, retry: retry)
                .glassEffect(.regular, in: .rect(cornerRadius: 22, style: .continuous))
                .padding(.horizontal, 12)
        }
    }
}
