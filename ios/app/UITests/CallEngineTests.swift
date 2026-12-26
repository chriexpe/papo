//! The call engine in the library that the app links: whether everything it needs of GStreamer is in
//! there and starts on this iOS. The microphone and the camera are made up, and nobody answers.

import PapoNative
import XCTest

final class CallEngineTests: XCTestCase {
    func testTheEngineOffersACall() {
        XCTAssert(papo_ios_initialize(), "GStreamer starts with all its parts")
        XCTAssertEqual(papo_ios_call_proof(), 0, "the engine opens a microphone and offers a call")
    }
}
