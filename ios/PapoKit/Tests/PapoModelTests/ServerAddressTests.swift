import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ServerAddressTests {
    @Test(arguments: [
        ("https://papo.example", "papo.example"),
        ("http://192.168.0.5:8080", "192.168.0.5:8080"),
        ("https://papo.example/chat/", "papo.example/chat"),
    ])
    func aSavedAddressIsReadWithoutItsScheme(typed: String, short: String) throws {
        let address = try canonicalServerAddress(address: typed)
        let server = FfiSavedServer(id: address.id, address: address.canonical, addedAtUs: 0)
        #expect(server.shortAddress == short)
    }
}
