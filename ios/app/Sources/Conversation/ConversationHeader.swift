//! What lies over the top of a conversation: the pill with its title, out of which its search grows,
//! and under it why its server cannot be reached.

import PapoModel
import SwiftUI

struct ConversationHeader: View {
    let account: OpenAccount
    /// Nil until the account's channels and direct conversations are known.
    let subject: ConversationSubject?
    let search: ConversationSearch
    let actions: MessageActions
    @Binding var topicShown: Bool
    /// How far down the messages are covered while they can be read. Set here.
    @Binding var height: CGFloat
    /// Whether there is nothing to search here, or pinned.
    let isGone: Bool
    let showPins: () -> Void
    let showPeople: () -> Void
    let openHit: (_ hit: SearchHit) -> Void
    let back: () -> Void

    private var trouble: ConnectionTrouble? { account.facts.connection.trouble }
    private var canBeSearched: Bool { subject != nil && !isGone }

    var body: some View {
        VStack(spacing: 0) {
            TopPill {
                if search.isOpen, let subject {
                    SearchPanel(
                        search: search, subject: subject, account: account, actions: actions,
                        open: openHit
                    )
                    .transition(.blurReplace)
                } else {
                    ConversationTitle(
                        subject: subject, topicShown: $topicShown,
                        showSearch: canBeSearched ? { showSearch() } : nil,
                        showPins: isGone ? nil : showPins, showPeople: showPeople, back: back
                    )
                    .transition(.blurReplace)
                }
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
        .onGeometryChange(for: CGFloat?.self) { [isOpen = search.isOpen] proxy in
            // The messages stay where they are behind the search.
            isOpen ? nil : proxy.size.height
        } action: { height in
            if let height { self.height = height }
        }
        .onChange(of: isGone) {
            if isGone { search.close() }
        }
    }

    private func showSearch() {
        topicShown = false
        search.open()
    }
}
