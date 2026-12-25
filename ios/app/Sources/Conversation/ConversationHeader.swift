//! What lies over the top of a conversation: the pill with its title, and under it why its server
//! cannot be reached.

import PapoModel
import SwiftUI

struct ConversationHeader: View {
    let account: OpenAccount
    /// Nil until the account's channels and direct conversations are known.
    let subject: ConversationSubject?
    @Binding var topicShown: Bool
    /// How far down the messages are covered. Set here.
    @Binding var height: CGFloat
    /// Nil for a conversation that is gone.
    let showPins: (() -> Void)?
    let showPeople: () -> Void
    let back: () -> Void

    private var trouble: ConnectionTrouble? { account.facts.connection.trouble }

    var body: some View {
        VStack(spacing: 0) {
            TopPill {
                ConversationTitle(
                    subject: subject, topicShown: $topicShown, showPins: showPins,
                    showPeople: showPeople, back: back)
            }
            if let trouble {
                ConnectionPill(trouble: trouble) {
                    // Refused only while the SDK is asking already.
                    try? account.session.reconnect()
                }
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: trouble == nil)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            self.height = height
        }
    }
}
