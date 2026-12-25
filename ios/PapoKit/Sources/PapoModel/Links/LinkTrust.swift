//! Which links open at once and which ask first: the settings "Confirm external links" and "Trusted
//! domains" of this iPhone. Everything that leads out of Papo asks here. Showing the question and
//! opening the link is the app's.

public import Foundation
public import Observation

@MainActor
@Observable
public final class LinkTrust {
    public enum Answer: Equatable, Sendable {
        /// This address, which for mail can be less than the link's own.
        case open(URL)
        case ask(OutsideLink)
        /// It leads neither to a page nor to a mail.
        case refuse
    }

    /// Whether a link to a host that nobody trusts yet asks first.
    public var asksFirst: Bool { didSet { store.set(asksFirst, forKey: Self.asksFirstKey) } }

    /// The hosts whose links open without a question, in the order of the alphabet. Each stands for
    /// itself alone, and not for what comes before it with a dot.
    public private(set) var domains: [String] {
        didSet { store.set(domains, forKey: Self.domainsKey) }
    }

    /// They stay as they are once a version is out.
    private static let asksFirstKey = "settings.confirmsLinks"
    private static let domainsKey = "settings.trustedDomains"

    @ObservationIgnored private let store: UserDefaults

    public init(store: UserDefaults = .standard) {
        self.store = store
        asksFirst = store.object(forKey: Self.asksFirstKey) as? Bool ?? true
        domains = store.stringArray(forKey: Self.domainsKey) ?? []
    }

    /// What a tap on `link` does. `serverAddress` is the one of the server that it came from, whose
    /// own links need no question.
    public func answer(to link: URL, fromServer serverAddress: String?) -> Answer {
        if link.scheme?.lowercased() == "mailto" {
            // It only opens the mail app, where nothing is sent without the person.
            return link.mailOnly.map(Answer.open) ?? .refuse
        }
        guard let page = OutsideLink(link) else { return .refuse }
        let ownHost = serverAddress.flatMap { URL(string: $0) }?.openedHost
        let isKnown = page.host == ownHost || domains.contains(page.host)
        return asksFirst && !isKnown ? .ask(page) : .open(link)
    }

    public func trust(_ host: String) {
        guard !domains.contains(host) else { return }
        domains = (domains + [host]).sorted()
    }

    public func distrust(_ host: String) {
        domains.removeAll { $0 == host }
    }
}
