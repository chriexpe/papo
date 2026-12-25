//! Which measured delay belongs to the connection that is up. The SDK measures one with each heartbeat,
//! which is longer than a test may wait.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct RoundTripTests {
    private let measured = FfiRoundTripState.measured(
        value: FfiRoundTrip(generation: 2, roundTripUs: 42_900))

    @Test func aDelayCountsOnlyForTheConnectionThatIsUp() {
        let delay = RoundTrip()
        delay.learn(measured)
        #expect(delay.milliseconds == nil)
        delay.learn(FfiConnectionStatus(generation: 2, state: .online))
        #expect(delay.milliseconds == 42)
        for later: FfiConnectionStatus in [
            .init(generation: 2, state: .offline), .init(generation: 3, state: .connecting),
            .init(generation: 3, state: .online),
        ] {
            delay.learn(later)
            #expect(delay.milliseconds == nil)
        }
    }

    @Test func aMeasurementThatIsTakenBackLeavesNone() {
        let delay = RoundTrip()
        delay.learn(FfiConnectionStatus(generation: 2, state: .online))
        delay.learn(measured)
        delay.learn(.unmeasured)
        #expect(delay.milliseconds == nil)
    }
}
