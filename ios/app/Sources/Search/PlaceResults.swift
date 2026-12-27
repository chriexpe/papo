//! What the search over all places shows: where it looks while nothing is written, then what it offers
//! or finds. It knows nothing of the field, which is a tab's and could as well stand over a list.

import PapoFFI
import PapoModel
import SwiftUI

struct PlaceResults: View {
    let search: PlaceSearch
    /// Opens something that was found over the place where it belongs.
    let open: (_ page: Page, _ home: Place) -> Void

    @Environment(AppModel.self) private var model
    @State private var people: PeopleShown?
    @State private var cards = CardReader()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 8)
                .padding(.bottom, 16)
        }
        // It stays under what is offered, which is a part of what is written.
        .scrollDismissesKeyboard(search.messages?.offer == nil ? .immediately : .never)
        .onChange(of: outcome) { _, outcome in
            // An answer can also come while something that was found shows instead.
            if let outcome, search.isShowing { speak(outcome) }
        }
        .peoplePanel($people)
        .asksForDay(of: search.messages)
        // Of its own, since the results have to stay the same view while there is no account.
        .background {
            if let account = search.account { Color.clear.readsCards(cards, of: account) }
        }
    }

    @ViewBuilder private var content: some View {
        if search.text.isEmpty {
            Text(verbatim: reach)
                .font(.subheadline)
                .foregroundStyle(Color.papoMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 28)
                .padding(.vertical, 32)
                .accessibilityIdentifier("search-reach")
        }
        if let messages = search.messages, let account = search.account,
            let offer = messages.offer
        {
            SearchOffers(offer: offer, search: messages, account: account, limit: .infinity)
        } else if !search.text.isEmpty {
            if let messages = search.messages { MoreFilters(search: messages) }
            names
            if let messages = search.messages, let account = search.account {
                MessagesFound(
                    search: messages, account: account,
                    server: model.serverName(of: account.id) ?? "",
                    actions: .leadingOut(of: account, in: model, cards: cards),
                    // Otherwise the names and the messages have one line together.
                    saysNone: search.isOnlyForMessages
                ) { hit in
                    open(
                        .conversation(
                            account: account.id, channelId: hit.channelId,
                            message: .found(hit.place)), .chats)
                }
            }
            if search.findsNothing {
                Text("Nothing here matches that.")
                    .foregroundStyle(Color.papoMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .accessibilityIdentifier("search-nothing")
            }
        }
    }

    @ViewBuilder private var names: some View {
        let typed = search.text.typed
        if let account = search.account {
            NameSection(
                name: String(localized: "Channels"), items: search.names.channels, typed: typed
            ) { channel in
                FoundChannelRow(channel: channel) {
                    open(.conversation(account: account.id, channelId: channel.id), .chats)
                }
            }
        }
        NameSection(
            name: String(localized: "People"), items: search.names.people, typed: typed
        ) { person in
            FoundPersonRow(person: person) { open(person) }
        }
    }

    /// Their conversation, or their profile when there is none yet.
    private func open(_ person: FoundNames.Person) {
        if let channelId = person.channelId {
            open(.conversation(account: person.account, channelId: channelId), .direct)
        } else if let account = model.open[person.account] {
            people = PeopleShown(account: account, person: person.userId)
        }
    }

    /// Where the search looks. No server searches the messages of all direct conversations.
    private var reach: String {
        guard let account = search.account, let server = model.serverName(of: account.id) else {
            return String(localized: "All your direct conversations by name.")
        }
        return String(
            localized:
                "Channels, people and messages in \(server), and all your direct conversations by name."
        )
    }

    /// For VoiceOver, whose focus is in the field. Nil until it is known.
    private var outcome: String? {
        // Until the server answers, what shows is what the last text found.
        guard search.messages?.found.isAsking != true else { return nil }
        if search.findsNothing { return String(localized: "Nothing here matches that.") }
        guard let messages = search.messages, let account = search.account else { return nil }
        return messages.found.outcome(during: account.facts.connection.trouble)
    }
}

/// The messages of the server that Chats shows, under its name.
private struct MessagesFound: View {
    let search: MessageSearch
    let account: OpenAccount
    let server: String
    let actions: MessageActions
    /// Whether to say so when there are none.
    let saysNone: Bool
    let open: (_ hit: SearchHit) -> Void

    private var found: FoundMessages { search.found }

    var body: some View {
        switch found.content {
        case .nothing:
            EmptyView()
        case .searching:
            WhenSlow {
                ProgressView().accessibilityLabel("Searching")
                    .frame(maxWidth: .infinity, minHeight: 72)
            }
        case .hits:
            SectionName(String(localized: "Messages in \(server)"))
            FoundCards(found: found, account: account, actions: actions, open: open)
                .padding(.bottom, FoundCards.gap)
                .opacity(found.isOutdated ? 0.5 : 1)
        case .noMatches:
            if saysNone { NoMessagesFound(search: search, account: account) }
        case .failed:
            NoMessagesFound(search: search, account: account)
        }
    }
}
