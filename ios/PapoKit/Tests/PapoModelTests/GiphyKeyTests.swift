import Foundation
import Testing

@testable import PapoModel

@Suite struct GiphyKeyTests {
    @Test(arguments: [
        nil, "", "  \n", "$(PAPO_GIPHY_API_KEY)", "two words", "ke\u{0}y", "schlüssel",
    ])
    func aBuildWithoutAUsableKeyHasNone(given: String?) {
        #expect(giphyKey(given) == nil)
    }

    @Test func whatIsAroundAKeyIsNoPartOfIt() {
        #expect(giphyKey(" abc123\n") == Data("abc123".utf8))
        #expect(giphyKey(String(repeating: "x", count: 1025)) == nil)
    }
}
