//! What a search found, under its field: how many messages, where it looked, and the messages. Or
//! why there are none.

import PapoFFI
import PapoModel
import SwiftUI

struct SearchResults: View {
    let search: MessageSearch
    let account: OpenAccount
    let actions: MessageActions
    let open: (_ hit: SearchHit) -> Void

    private var found: FoundMessages { search.found }

    var body: some View {
        VStack(spacing: 0) {
            line
            switch found.content {
            case .nothing:
                EmptyView()
            case .searching:
                WhenSlow {
                    ProgressView().accessibilityLabel("Searching").frame(minHeight: 72)
                }
            case .hits:
                hits
                    .opacity(found.isOutdated ? 0.5 : 1)
                    .animation(.smooth(duration: 0.25), value: found.isOutdated)
            case .noMatches:
                SearchNotice(words: outcome ?? "") {
                    if !search.text.filters.isEmpty {
                        LinkButton(name: "Clear filters") { search.clearFilters() }
                            .accessibilityIdentifier("search-clear-filters")
                    }
                }
            case .failed:
                SearchNotice(words: outcome ?? "") {
                    LinkButton(name: "Retry", action: retry)
                        .accessibilityIdentifier("search-retry")
                }
            }
        }
        .onChange(of: found.isAsking ? nil : found.content) { _, answer in
            if answer != nil, let outcome { speak(outcome) }
        }
    }

    private var outcome: String? {
        found.outcome(during: account.facts.connection.trouble)
    }

    private var line: some View {
        HStack(spacing: 0) {
            Text(verbatim: found.count?.words ?? "")
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .accessibilityIdentifier("search-count")
            Spacer(minLength: 8)
            if search.reachesServer { SearchScopeMenu(search: search) }
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .frame(minHeight: search.reachesServer ? 44 : 32)
    }

    @ViewBuilder private var hits: some View {
        let list = ScrollView {
            LazyVStack(spacing: 8) { cards }.padding(room)
        }
        .scrollDismissesKeyboard(.immediately)
        .mask { fade }
        // A list takes all the height that it is given, and these may need less.
        if found.hits.count <= 5 {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 8) { cards }.padding(room)
                list
            }
        } else {
            list
        }
    }

    private let room = EdgeInsets(top: 4, leading: 10, bottom: 12, trailing: 10)

    @ViewBuilder private var cards: some View {
        ForEach(found.hits) { hit in
            ResultCard(hit: hit, account: account, actions: actions) { open(hit) }
                .onAppear { found.reached(hit) }
        }
        switch found.paging {
        case .idle: EmptyView()
        case .loading:
            ProgressView().accessibilityLabel("Loading messages").frame(minHeight: 44)
        case .failed:
            RetryButton { found.loadMore() }
        }
    }

    /// The cards go under the line above them. iOS would cut them off at its edge.
    private var fade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 8)
            Color.black
        }
    }

    private func retry() {
        // It asks by itself as soon as there is a connection.
        if account.facts.connection.trouble != nil { try? account.session.reconnect() }
        found.retry()
    }
}

/// Where the search looks.
private struct SearchScopeMenu: View {
    let search: MessageSearch

    var body: some View {
        Menu {
            Picker("Search in", selection: scope) {
                Text("This server").tag(MessageSearch.Scope.server)
                Text("This channel").tag(MessageSearch.Scope.conversation)
            }
        } label: {
            HStack(spacing: 4) {
                Text(name)
                Image(decorative: "chevron-down")
            }
            .font(.subheadline)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("Search in")
        .accessibilityValue(Text(name))
        .accessibilityIdentifier("search-scope")
    }

    private var name: LocalizedStringKey {
        search.scope == .server ? "This server" : "This channel"
    }

    private var scope: Binding<MessageSearch.Scope> {
        Binding {
            search.scope
        } set: { scope in
            search.look(in: scope)
        }
    }
}

/// `Notice` fills a screen. This is one line, with what can be done about it.
private struct SearchNotice<Action: View>: View {
    let words: String
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: 4) {
            Text(verbatim: words)
                .foregroundStyle(Color.papoMuted)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("search-notice")
            action
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }
}
