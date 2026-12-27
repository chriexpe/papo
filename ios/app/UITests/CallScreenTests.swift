//! Someone in a call who shares their screen, which iOS lets an app do from 27 on. Whether iOS's own panel
//! works in the Simulator, Apple does not say. Where it does not, that is an expected failure.

import XCTest

@MainActor final class CallScreenTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testTheOwnScreenIsShared() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        server.answerCalls()
        try await server.seat(2, showsCamera: true)

        app.launch()
        try signIn(at: server)
        row("channel-row", saying: LoopbackServer.voiceChannel).tap()
        try see("before the call", named("call-join"))
        named("call-join").tap()
        allowTheMicrophone()
        try see("the call", named("call-leave"))
        XCTAssert(
            row("call-caption", saying: "Connecting…").waitForNonExistence(timeout: 60),
            "the call connects")
        if #available(iOS 27, *) {
            try see("the way to share", named("call-share"))
            await part("their own screen") { try await shareTheScreen() }
        } else {
            XCTAssertFalse(named("call-share").exists, "this iOS cannot share a screen")
        }
        XCTAssert(named("call-leave").exists, "the call goes on")
        named("call-leave").tap()
        try see("after the call", named("call-join"))
    }

    private func shareTheScreen() async throws {
        named("call-share").tap()
        try await Task.sleep(for: .seconds(3))
        keep("what iOS asks")
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        keepElements(of: system, as: "iOS after the question")
        keepElements(of: app, as: "Papo after the question")
        agree(in: [system, app])
        guard named("call-own-screen").waitForExistence(timeout: patience) else {
            keep("nothing is shared")
            // An answer that iOS never gives must not hold on to the call.
            app.activate()
            XCTExpectFailure("whether iOS's panel works in the Simulator is not known")
            XCTFail("nothing was shared")
            return
        }
        expect("the others see it", within: 60) {
            self.named("call-share-state").label == "You’re sharing your screen"
        }
        keep("the own screen is shared")
        XCTAssertEqual(named("call-share").label, "Stop sharing")
        XCUIDevice.shared.press(.home)
        try await Task.sleep(for: .seconds(4))
        keep("another place while it is shared")
        app.activate()
        try see("still shared", named("call-own-screen"))
        named("call-stop-sharing").tap()
        XCTAssert(
            named("call-own-screen").waitForNonExistence(timeout: patience),
            "it is not shared any more")
        expect("it can be shared again") { self.named("call-share").label == "Share screen" }
        keep("the call without the own screen")
    }

    /// Presses what looks like a yes, wherever iOS shows it.
    private func agree(in places: [XCUIApplication]) {
        let yes = NSPredicate(
            format: "label BEGINSWITH[c] 'Share' OR label BEGINSWITH[c] 'Start' OR label == 'Allow'"
        )
        // iOS may ask a second time, for the permission.
        for _ in 1...2 {
            for place in places {
                let button = place.buttons.matching(yes).matching(
                    NSPredicate(format: "identifier != 'call-share'")
                ).firstMatch
                guard button.waitForExistence(timeout: 5) else { continue }
                button.tap()
                keep("after a yes to iOS")
                break
            }
        }
    }

    private func keepElements(of place: XCUIApplication, as name: String) {
        let elements = XCTAttachment(string: place.debugDescription)
        elements.name = name
        elements.lifetime = .keepAlways
        add(elements)
    }
}
