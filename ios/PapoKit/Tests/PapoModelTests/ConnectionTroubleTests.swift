import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ConnectionTroubleTests {
    @Test func oneAccountThatHearsItsServerIsEnoughForAList() {
        #expect(ConnectionTrouble.shared(by: [.offline, .online]) == nil)
        #expect(ConnectionTrouble.shared(by: []) == nil)
    }

    @Test func withoutAnyConnectionItSaysWhetherOneIsOnItsWay() {
        #expect(ConnectionTrouble.shared(by: [.offline, .backoff(retryAfterMs: 1)]) == .offline)
        #expect(ConnectionTrouble.shared(by: [.offline, .connecting]) == .reconnecting)
    }
}
