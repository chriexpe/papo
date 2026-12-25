import PapoFFI
import Testing

@testable import PapoModel

@Suite struct MessageLinkTests {
    private func links(in source: String) -> [MessageLink] {
        parseMessageContent(source: source).blocks().links
    }

    @Test func eachLinkIsListedOnceInTheOrderOfTheText() {
        let links = links(
            in: "- https://b.example\n- [a](https://a.example/x)\n\nhttps://b.example")
        #expect(
            links.map(\.url.absoluteString) == ["https://b.example", "https://a.example/x"])
    }

    @Test func aLinkIsNamedAfterWhereItLeadsAndNotAfterItsWords() {
        let page = links(in: "[bank.example](https://thief.example/a)")
        #expect(page.map(\.name) == ["thief.example"])
        let mail = links(in: "[write](mailto:ana@papo.example)")
        #expect(mail.map(\.name) == ["ana@papo.example"])
    }

    @Test func linksToTheSameHostAreToldApart() {
        let links = links(
            in: "https://papo.example/a?b=1 https://papo.example/c https://other.example/d")
        #expect(links.map(\.name) == ["papo.example/a?b=1", "papo.example/c", "other.example"])
        let sections = self.links(in: "https://papo.example/a#one https://papo.example/a#two")
        #expect(sections.map(\.name) == ["papo.example/a#one", "papo.example/a#two"])
    }

    @Test func aLinkInASpoilerIsLeftOut() {
        #expect(links(in: "||https://secret.example||").isEmpty)
        let both = links(in: "||https://a.example|| and https://a.example")
        #expect(both.map(\.name) == ["a.example"])
    }
}
