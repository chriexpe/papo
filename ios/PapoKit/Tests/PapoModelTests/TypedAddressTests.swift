import Testing

@testable import PapoModel

@Suite struct TypedAddressTests {
    @Test(arguments: [
        ("ftp://papo.example", TypedAddress.Problem.scheme),
        ("https://ana:secret@papo.example", .userinfo),
        ("ana@papo.example", .userinfo),
        ("papo.example?join=1", .query),
        ("papo.example/#start?now", .fragment),
        ("not an address", .malformed),
        ("https://", .malformed),
        ("papo.example:port", .malformed),
    ])
    func whatIsWrongIsNamed(typed: String, problem: TypedAddress.Problem) {
        let address = TypedAddress(typed)
        #expect(address.problem == problem)
        #expect(address.server == nil && !address.isEmpty)
    }

    @Test(arguments: ["", "  \n"])
    func nothingTypedIsNoMistake(typed: String) {
        #expect(TypedAddress(typed).isEmpty)
    }

    @Test(arguments: ["papo.example", " https://papo.example/ ", "HTTPS://PAPO.example"])
    func anAddressWithoutASchemeMeansHttps(typed: String) {
        #expect(TypedAddress(typed).server?.canonical == "https://papo.example")
    }

    @Test(arguments: [
        ("papo.example", false),
        ("http://papo.example", true),
        ("http://8.8.8.8:8080/papo", true),
        ("http://172.32.0.1", true),
        ("http://10.example", true),
        ("http://localhost:8080", false),
        ("http://127.0.0.1", false),
        ("http://[::1]:8080", false),
        ("http://10.0.0.2", false),
        ("http://172.16.0.2", false),
        ("http://192.168.0.2:8080", false),
        ("http://nas.local", false),
    ])
    func onlyPlainHttpThatLeavesTheNetworkIsUnencrypted(typed: String, isUnencrypted: Bool) {
        #expect(TypedAddress(typed).problem == nil)
        #expect(TypedAddress(typed).isUnencrypted == isUnencrypted)
    }

    @Test(arguments: [
        ("http://127.0.0.1:8080", false),
        ("http://localhost", false),
        ("https://papo.example", false),
        ("https://192.168.0.2", true),
        ("https://169.254.1.1", true),
        ("http://172.31.255.1:8080/papo", true),
        ("https://nas.local:8443", true),
    ])
    func thisDeviceIsNotItsNetwork(address: String, isOnLocalNetwork: Bool) {
        #expect(ServerHost(address: address).isOnLocalNetwork == isOnLocalNetwork)
    }
}
