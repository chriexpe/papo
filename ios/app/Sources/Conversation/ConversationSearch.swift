//! The search of a conversation: what grows out of its title pill, the shade that lies over the
//! messages meanwhile, and for how long it is there. `MessageSearch` searches.

import PapoModel
import SwiftUI

@Observable
final class ConversationSearch {
    let messages: MessageSearch
    fileprivate(set) var isOpen = false
    /// How high what is under the field may become.
    fileprivate(set) var room: CGFloat = 400

    init(of account: OpenAccount, channelId: String) {
        messages = MessageSearch(of: account, channelId: channelId, language: .shown)
    }

    func open() {
        withAnimation(Self.growing) { isOpen = true }
    }

    /// What is written and found stays for the next time, until the page goes.
    func close() {
        endWriting()
        fold()
    }

    /// Closes by itself, which may be under the page of another conversation. Whoever writes there
    /// keeps the keyboard.
    func fold() {
        withAnimation(Self.growing) { isOpen = false }
    }

    /// The field stays for as long as it takes to fold, and the keyboard would stay with it.
    func endWriting() {
        UIViewController.onTop?.view.window?.endEditing(true)
    }

    private static var growing: Animation {
        UIAccessibility.isReduceMotionEnabled ? .smooth : .bouncy(duration: 0.45)
    }
}

extension View {
    /// Goes over the messages and the composer, under the title. Only the search can be used while it
    /// is open.
    func shaded(by search: ConversationSearch) -> some View {
        modifier(SearchShade(search: search))
    }
}

private struct SearchShade: ViewModifier {
    let search: ConversationSearch

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            // Never `accessibilityHidden(false)`: that brings back what is hidden inside, such as the
            // halos, for VoiceOver to find and for tests to call in the way.
            .accessibilityHidden(true, isEnabled: search.isOpen)
            .overlay {
                Color.black.opacity(search.isOpen ? 0.45 : 0)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { height in
                        search.room = height * 0.7 - ConversationTitle.room
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(search.isOpen)
                    .onTapGesture { search.close() }
                    .accessibilityHidden(true)
            }
            .pageTask { await model.keepFollowing { try await search.messages.follow() } }
    }
}

/// What is in the title pill while the search is open.
struct SearchPanel: View {
    let search: ConversationSearch
    let subject: ConversationSubject
    let account: OpenAccount
    let actions: MessageActions
    let open: (_ hit: SearchHit) -> Void

    @Environment(AppModel.self) private var model
    /// Not the page's: a card may be cut here and not in its row.
    @State private var cards = CardReader()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                IconButton("chevron-left", "Close") { search.close() }
                    .accessibilityIdentifier("close-search")
                SearchField(search: search.messages, account: account, prompt: prompt)
                    .padding(.trailing, 8)
            }
            .padding(.horizontal, 5)
            .frame(minHeight: 54)
            AtMost(height: search.room) {
                VStack(spacing: 0) {
                    if let offer = search.messages.offer {
                        SearchOffers(offer: offer, search: search.messages, account: account)
                    } else if search.messages.found.content != .nothing {
                        MoreFilters(search: search.messages)
                        SearchResults(
                            search: search.messages, account: account, actions: actionsHere,
                            open: open)
                    }
                }
            }
        }
        .animation(.smooth(duration: 0.25), value: search.messages.offer)
        .animation(.smooth(duration: 0.25), value: search.messages.found.content)
        .accessibilityAction(.escape) { search.close() }
        .readsCards(cards, of: account)
        .asksForDay(of: search.messages)
    }

    private var actionsHere: MessageActions {
        var actions = actions
        actions.cards = cards
        return actions
    }

    private var prompt: String {
        let isEverywhere = search.messages.reachesServer && search.messages.scope == .server
        guard isEverywhere, let server = model.serverName(of: account.id) else {
            return subject.searchPrompt
        }
        return String(localized: "Search \(server)")
    }
}

extension ConversationSubject {
    /// In the empty field of a search that looks only here.
    fileprivate var searchPrompt: String {
        switch self {
        case .channel: String(localized: "Search #\(name)")
        case .person: String(localized: "Search @\(name)")
        }
    }
}
