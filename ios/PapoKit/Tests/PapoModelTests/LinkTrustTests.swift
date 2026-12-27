//! Which links open at once, and what a link and a typed domain really name.

import Foundation
import Testing

@testable import PapoModel

@MainActor
@Suite struct LinkTrustTests {
    private let name = "LinkTrustTests." + UUID().uuidString
    private let server = "https://papo.example.com:8443"

    private func withTrust(_ body: (LinkTrust, UserDefaults) throws -> Void) throws {
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        try body(LinkTrust(store: store), store)
    }

    /// What a tap does: "opens" with the address, "asks for" with the host, or "refuses".
    private func tap(_ link: String, _ trust: LinkTrust, server: String? = nil) -> String {
        guard let url = URL(string: link) else { return "no link" }
        return switch trust.answer(to: url, fromServer: server) {
        case .open(let address): "opens \(address.absoluteString)"
        case .ask(let page): "asks for \(page.host)"
        case .refuse: "refuses"
        }
    }

    @Test func theServersOwnLinksAndMailOpenAtOnce() throws {
        try withTrust { trust, _ in
            for own in ["https://papo.example.com/invite", "https://PAPO.example.com/"] {
                #expect(tap(own, trust, server: server) == "opens \(own)")
                // It is another server's then.
                #expect(tap(own, trust) == "asks for papo.example.com")
            }
            let mail = "mailto:lia@example.com?subject=Hi%20there&body=See%20you"
            #expect(tap(mail, trust, server: server) == "opens \(mail)")
        }
    }

    @Test func mailTakesNothingThatReachesThePersonsFiles() throws {
        try withTrust { trust, _ in
            let sly =
                "mailto:lia@example.com?attach=/etc/passwd&subject=Hi&%61ttachment=~/.ssh/id&BCC=a@b.org#x"
            #expect(tap(sly, trust) == "opens mailto:lia@example.com?subject=Hi&BCC=a@b.org")
            #expect(
                tap("mailto:lia@example.com?attach=/etc/passwd", trust)
                    == "opens mailto:lia@example.com")
        }
    }

    @Test func otherHostsAskUntilTheyAreTrusted() throws {
        try withTrust { trust, _ in
            let guide = "https://lumen.example.org/guide"
            #expect(tap(guide, trust, server: server) == "asks for lumen.example.org")
            trust.trust("lumen.example.org")
            #expect(tap(guide, trust, server: server) == "opens \(guide)")
            // What comes before it with a dot is a host of its own.
            for other in ["docs.lumen.example.org", "example.org"] {
                #expect(tap("https://\(other)/", trust, server: server) == "asks for \(other)")
            }
            trust.distrust("lumen.example.org")
            #expect(tap(guide, trust, server: server) == "asks for lumen.example.org")
        }
    }

    @Test func withoutTheQuestionEveryPageOpensAndNothingElse() throws {
        try withTrust { trust, _ in
            trust.asksFirst = false
            let guide = "https://lumen.example.org/guide"
            #expect(tap(guide, trust) == "opens \(guide)")
            for other in [
                "ftp://lumen.example.org/", "file:///etc/passwd", "tel:123", "javascript:alert(1)",
                "nothing",
            ] {
                #expect(tap(other, trust) == "refuses")
            }
        }
    }

    @Test func aLinkIsAskedForByTheHostThatItOpens() throws {
        try withTrust { trust, _ in
            for (link, host) in [
                ("https://papo.example.com@evil.example.net/", "evil.example.net"),
                ("https://papo.example.com:443@evil.example.net/", "evil.example.net"),
                ("https://%65vil.example.net/", "evil.example.net"),
                ("https://evil.example.net/@papo.example.com", "evil.example.net"),
                ("https://papo.example.com.evil.example.net/", "papo.example.com.evil.example.net"),
                ("https://EVIL.example.net:8443/a?b#c", "evil.example.net"),
            ] {
                #expect(tap(link, trust, server: server) == "asks for \(host)")
                let page = try #require(URL(string: link).flatMap { OutsideLink($0) })
                let parts = page.parts
                #expect(parts.before + parts.host + parts.after == page.url.absoluteString)
                #expect(parts.host.removingPercentEncoding?.lowercased() == host)
            }
        }
    }

    @Test func whatIsTrustedOutlivesTheAppAndIsKeptOnce() throws {
        try withTrust { trust, store in
            #expect(trust.asksFirst && trust.opensInside && trust.domains.isEmpty)
            for host in ["papo.example", "example.org", "papo.example"] { trust.trust(host) }
            trust.asksFirst = false
            trust.opensInside = false
            let after = LinkTrust(store: store)
            #expect(after.domains == ["example.org", "papo.example"] && !after.asksFirst)
            #expect(!after.opensInside)
        }
    }

    @Test func aTypedDomainIsItsHostInLowerCase() {
        #expect(typedDomain("example.org") == "example.org")
        #expect(typedDomain("  Example.ORG. ") == "example.org")
        #expect(typedDomain("https://docs.example.org/guide?x=1") == "docs.example.org")
        #expect(typedDomain("example.org:8080/a") == "example.org")
        #expect(typedDomain("xn--bcher-kva.example") == "xn--bcher-kva.example")
    }

    @Test func whatNamesNoSiteIsNoDomain() {
        for typed in [
            "", " ", "example", "two words.org", "ftp://example.org", "10.0.0.1", "10.1",
            "localhost", "[::1]", "a..org", ".org", "https://",
        ] {
            #expect(typedDomain(typed) == nil, "\(typed)")
        }
    }
}
