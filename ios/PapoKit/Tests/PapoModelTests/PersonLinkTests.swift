import Foundation
import Testing

@testable import PapoModel

@Suite struct PersonLinkTests {
    @Test func aLinkLeadsBackToThePerson() throws {
        let id = "40000000-0000-4000-8000-000000000001"
        let url = try #require(PersonLink.url(to: id))
        #expect(PersonLink.userId(in: url) == id)
    }

    @Test func anotherAddressIsNobody() throws {
        let page = try #require(URL(string: "https://example.invalid/papo-person:1"))
        #expect(PersonLink.userId(in: page) == nil)
    }
}
