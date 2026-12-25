//! The messages that a search found as cards, and what stands in their place when there are none, for
//! every screen that searches messages.

import PapoModel
import SwiftUI

/// The rows of a stack, which gets the next ones as they come near.
struct FoundCards: View {
    let found: FoundMessages
    let account: OpenAccount
    let actions: MessageActions
    let open: (_ hit: SearchHit) -> Void

    /// Between two of them.
    static let gap: CGFloat = 8

    var body: some View {
        ForEach(found.hits) { hit in
            ResultCard(hit: hit, account: account, actions: actions) { open(hit) }
                .onAppear { found.reached(hit) }
                .onDisappear { found.left(hit) }
        }
        switch found.paging {
        case .idle: EmptyView()
        case .loading:
            ProgressView().accessibilityLabel("Loading messages")
                .frame(maxWidth: .infinity, minHeight: 44)
        case .failed:
            RetryButton { found.loadMore() }.frame(maxWidth: .infinity)
        }
    }
}

/// Why there are none, in one line, with what can be done about it. `Notice` fills a screen.
struct NoMessagesFound: View {
    let search: MessageSearch
    let account: OpenAccount

    var body: some View {
        VStack(spacing: 4) {
            Text(
                verbatim: search.found.outcome(during: account.facts.connection.trouble) ?? ""
            )
            .foregroundStyle(Color.papoMuted)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("search-notice")
            if search.found.content == .failed {
                LinkButton(name: "Retry", action: retry)
                    .accessibilityIdentifier("search-retry")
            } else if !search.text.filters.isEmpty {
                LinkButton(name: "Clear filters") { search.clearFilters() }
                    .accessibilityIdentifier("search-clear-filters")
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }

    private func retry() {
        // It asks by itself as soon as there is a connection.
        if account.facts.connection.trouble != nil { try? account.session.reconnect() }
        search.found.retry()
    }
}
