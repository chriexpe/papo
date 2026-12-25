import PapoFFI
import Testing

@testable import PapoModel

@Suite struct RecoveryLinkTests {
    private static let page = "https://papo.cyberasilo.online/passwordchange/"
    private static let app = "papo-reset://passwordchange/"

    @Test(arguments: [
        page + "Ab-_9", page + "Ab-_9/", app + "Ab-_9", app + "Ab-_9/", "  \(page)Ab-_9\n",
        "HTTPS://Papo.CyberAsilo.online:443/passwordchange/Ab-_9",
        "Papo-Reset://PasswordChange/Ab-_9",
    ])
    func whatAServerGivesOutIsALink(text: String) {
        let link = RecoveryLink(text)
        #expect(link?.token == "Ab-_9" && link?.server == nil)
    }

    @Test(arguments: [
        "", "Ab-_9", page, app, page + "a/b", page + "//", page + "a%2Fb", page + "ä",
        page + "a#b", page + String(repeating: "a", count: 257),
        "http://papo.cyberasilo.online/passwordchange/a",
        "https://papo.cyberasilo.online:8443/passwordchange/a",
        "https://papo.cyberasilo.online/passwordchanges/a",
        "https://papo.cyberasilo.online.example/passwordchange/a",
        "https://someone@papo.cyberasilo.online/passwordchange/a",
        "https://papo.example/passwordchange/a", "papo-reset://a", "papo-reset://other/a",
        "papo-reset://passwordchange:1/a", "papo://passwordchange/a",
    ])
    func everythingElseIsNone(text: String) {
        #expect(RecoveryLink(text) == nil)
    }

    @Test func aLinkMayNameItsServer() throws {
        let server = try canonicalServerAddress(address: "https://papo.example")
        #expect(RecoveryLink(Self.app + "a?server=https://papo.example/")?.server == server)
        #expect(RecoveryLink(Self.page + "a?server=papo.example")?.server == server)
        #expect(RecoveryLink(Self.page + "a?from=mail")?.server == nil)
    }

    @Test(arguments: [
        "a?server=", "a?server", "a?server=no%20address", "a?server=papo.example&server=b.example",
    ])
    func aLinkThatNamesItsServerBadlyIsNone(end: String) {
        #expect(RecoveryLink(Self.app + end) == nil)
    }

    @Test func nothingThatPrintsALinkShowsItsToken() throws {
        let link = try #require(RecoveryLink(Self.app + "Ab-_9"))
        var dumped = ""
        dump(link, to: &dumped)
        for text in ["\(link)", String(reflecting: link), String(describing: link as Any?), dumped]
        {
            #expect(!text.contains("Ab-_9"))
        }
    }
}
