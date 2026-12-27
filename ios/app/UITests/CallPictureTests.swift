//! Someone in a call where others show their camera and their screen: they see all of them, make one
//! large, hold on to it, and try to show themselves. A Mac has no camera for the iPhone it plays.

import XCTest

@MainActor final class CallPictureTests: Journey {
    private static let first = "member-00002"
    private static let second = "member-00003"

    /// Needs a device on which the app has saved nothing yet.
    func testPicturesOfACallAreSeenAndArranged() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        server.answerCalls()
        try await server.seat(2, showsCamera: true)
        try await server.seat(3)
        try await server.seat(4)

        app.launch()
        try signIn(at: server)
        try join()
        await part("the only camera") { try await seeTheOnlyCamera() }
        await part("cameras side by side") { try await seeCamerasSideBySide(on: server) }
        await part("one large") { try await makeOneLarge(on: server) }
        await part("a screen") { try await seeAScreen(on: server) }
        await part("the whole screen") { try await fillTheScreen() }
        await part("on its side") { try await turnThePhone() }
        await part("over a conversation") { try await readBesideAScreenAndACamera(on: server) }
        await part("outside of the app") { try await leaveTheAppAndComeBack() }
        await part("many people") { try await seeManyPeople(on: server) }
        await part("their own camera") { try showThemselves() }
        named("call-leave").tap()
        try see("after the call", named("call-join"))
    }

    private func join() throws {
        try see("voice channel", row("channel-row", saying: LoopbackServer.voiceChannel))
        row("channel-row", saying: LoopbackServer.voiceChannel).tap()
        try see("camera off before joining", named("call-arrival-camera"))
        named("call-join").tap()
        allowTheMicrophone()
        XCTAssert(named("call-leave").waitForExistence(timeout: patience), "the call is joined")
        XCTAssert(
            row("call-caption", saying: "Connecting…").waitForNonExistence(timeout: 60),
            "the call connects, and only then are there pictures")
    }

    private func seeTheOnlyCamera() async throws {
        try see("the only camera is large", tile(Self.first))
        expect("it is the large one") { self.tile(Self.first).isSelected }
        XCTAssert(row("call-face", saying: Self.second).exists, "the others are faces")
        try await settle("camera with its picture")
    }

    private func seeCamerasSideBySide(on server: LoopbackServer) async throws {
        try await server.seat(3, showsCamera: true)
        try see("two cameras", tile(Self.second))
        expect("nobody is large") { !self.tile(Self.first).isSelected }
        try await server.talk(3)
        XCTAssert(
            row("call-tile", saying: Self.second, "speaking").waitForExistence(timeout: patience),
            "who talks has a ring")
        try await settle("two cameras side by side, one of them talks")
    }

    private func makeOneLarge(on server: LoopbackServer) async throws {
        tile(Self.first).tap()
        expect("the tapped one is large") { self.tile(Self.first).isSelected }
        try await settle("the tapped one is large")
        named("call-pin").tap()
        expect("it is held") { self.named("call-pin").label == "Unpin" }
        tile(Self.second).press(forDuration: 1)
        try see("person of a picture", app.sliders["call-person-volume"])
        closePanel()
    }

    /// What is held stays large, and a screen is large as soon as nothing is held.
    private func seeAScreen(on server: LoopbackServer) async throws {
        try await server.seat(3, showsCamera: true, sharesScreen: true)
        try see("a screen beside the held camera", row("call-tile", saying: "sharing a screen"))
        XCTAssert(tile(Self.first).isSelected, "the held one stays large")
        named("call-pin").tap()
        expect("the screen is large") {
            self.row("call-tile", saying: "sharing a screen").isSelected
        }
        try await settle("a screen is large")
    }

    private func fillTheScreen() async throws {
        named("call-fullscreen").tap()
        XCTAssert(named("call-alone").waitForExistence(timeout: patience), "it fills the screen")
        keep("a picture alone")
        let close = named("call-alone-close").frame
        // XCTest goes on listing what is hidden, so only the picture tells that it went.
        try await Task.sleep(for: .seconds(3))
        try await settle("a picture alone, with nothing over it")
        named("call-alone").tap()
        keep("what lay over it again")
        // It goes after three seconds, for which a busy Mac can be too slow. Then a tap brings it back.
        for _ in 1...5 where !named("call-pin").exists {
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: close.midX, dy: close.midY)).tap()
            _ = named("call-pin").waitForExistence(timeout: 1)
        }
        try see("the call as before", named("call-pin"))
    }

    private func turnThePhone() async throws {
        let upright = app.frame.size
        XCUIDevice.shared.orientation = .landscapeLeft
        expect("the call lies on its side", within: patience) {
            self.app.frame.width > upright.width && self.named("call-leave").exists
        }
        try await settle("the call on its side")
        XCTAssertFalse(named("call-caption").exists, "there is nothing but the call")
        XCUIDevice.shared.orientation = .portrait
        expect("it is upright again", within: patience) { self.app.frame.size == upright }
        try see("the call upright again", named("call-caption"))
    }

    /// The screen comes by itself, and a camera when it is asked for.
    private func readBesideAScreenAndACamera(on server: LoopbackServer) async throws {
        app.buttons["Chat"].firstMatch.tap()
        try see("a screen over the messages", named("call-video"))
        try await settle("a screen over the messages, with its picture")
        write("I can see it", in: named("message"))
        try await settle("a screen while something is written")
        named("call-video-fold").tap()
        XCTAssert(named("call-video").waitForNonExistence(timeout: patience), "it folds away")
        named("call-capsule").tap()
        try see("the row of the call", named("call-row"))

        try await server.seat(3, showsCamera: true)
        XCTAssertFalse(named("call-video").exists, "a camera does not come by itself")
        named("call-row").tap()
        try see("what can be done about the call", named("call-show-video"))
        named("call-show-video").tap()
        try see("a camera over the messages", named("call-video"))
        try await settle("a camera over the messages, with its picture")
        named("call-video").tap()
        try see("back at the call", named("call-camera"))
        try await coverTheCameraAndComeBack()
        try await server.seat(3, showsCamera: true, sharesScreen: true)
        try see("the screen again", row("call-tile", saying: "sharing a screen"))
    }

    /// Two pages show the same picture, one over the other. What to look at: it moves in both, and in the
    /// lower one again once the upper one is gone.
    private func coverTheCameraAndComeBack() async throws {
        named("back").tap()
        try see("channels beside the call", row("channel-row", saying: LoopbackServer.emptyChannel))
        row("channel-row", saying: LoopbackServer.emptyChannel).tap()
        try see("a camera over another channel", named("call-video"))
        try await settle("a camera over another channel, with its picture")
        named("call-video").tap()
        try see("the call over that channel", named("call-camera"))
        try await settle("the call over that channel, with its picture")
        named("back").tap()
        try see("that channel again", named("call-video"))
        try await settle("that channel again, with its picture")
        named("back").tap()
        row("channel-row", saying: LoopbackServer.voiceChannel).tap()
        try see("the call from its own row", named("call-camera"))
    }

    /// The call goes on meanwhile. What iOS shows of it then is for the recording: the Simulator need not
    /// have a small window or a lock screen.
    private func leaveTheAppAndComeBack() async throws {
        XCUIDevice.shared.press(.home)
        XCTAssert(app.wait(for: .runningBackground, timeout: patience), "the app is left")
        try await settle("the call outside of the app")
        app.activate()
        try see("the call again", named("call-leave"))
        XCTAssertFalse(row("call-caption", saying: "Reconnecting…").exists, "it went on")
        try await settle("the call again, with its picture")
    }

    private func seeManyPeople(on server: LoopbackServer) async throws {
        // With these everybody of the server is there.
        for member: UInt32 in [0, 1, 5, 6, 7] {
            try await server.seat(member, showsCamera: member > 4)
        }
        expect("the title counts them") { self.named("call-people").value as? String == "9" }
        try await settle("everybody of the server in the call")
        named("call-people").tap()
        try see("everybody in the call", row("call-person-row", saying: Self.first))
        closePanel()
        row("call-tile", saying: "sharing a screen").tap()
        try await settle("many pictures side by side")
    }

    private func showThemselves() throws {
        named("call-camera").tap()
        allowTheCamera()
        try see("the camera did not start", named("outcome"))
        expect("the camera is off again") { self.named("call-camera").label == "Turn on camera" }
    }

    private func tile(_ name: String) -> XCUIElement { row("call-tile", saying: name) }

    /// The pictures come over the network and take their shape then, which moves the others.
    private func settle(_ stop: String) async throws {
        try await Task.sleep(for: .seconds(3))
        keep(stop)
    }
}
