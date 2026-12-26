//! Someone who joins a call: they see who is there, go in, make somebody quieter, read and write
//! meanwhile, and leave. A shared Mac may have no sound device, so whatever the app says of that is
//! waited for and not judged.

import XCTest

@MainActor final class CallTests: Journey {
    private static let quiet = "member-00002"
    private static let talker = "member-00003"

    /// Needs a device on which the app has saved nothing yet.
    func testACallIsJoinedAndGoesOnWhileThePersonReads() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        server.answerCalls()
        try await server.seat(2, isMuted: true)
        try await server.seat(3)

        app.launch()
        try signIn(at: server)
        try see(
            "people in the voice channel",
            row("voice-person", saying: Self.quiet, "microphone off"))
        XCTAssert(
            row("channel-row", saying: LoopbackServer.voiceChannel, "2 in the call").exists,
            "the channel says how many there are")

        try join()
        try await server.talk(3)
        try makeSomebodyQuieter()
        try turnTheSoundOffAndOn()
        try readAndWriteMeanwhile()
        try leaveFromChats()
    }

    /// The tap on the channel joins nothing.
    private func join() throws {
        row("channel-row", saying: LoopbackServer.voiceChannel).tap()
        try see("call before joining", named("call-join"))
        XCTAssertFalse(named("call-leave").exists, "nobody is in a call yet")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "call-person").count, 2)
        if named("call-join").label.hasSuffix("microphone off") {
            named("call-arrival-microphone").tap()
        }
        expect("the way in says that the microphone is on") {
            named("call-join").label.hasSuffix("microphone on")
        }
        named("call-join").tap()
        allowTheMicrophone()
        try see("call joined", named("call-leave"))
        // Nothing below needs the connection, and the picture tells whether there is one.
        _ = row("call-caption", saying: "Connecting…").waitForNonExistence(timeout: patience)
        closeTheNews()
        XCTAssert(
            row("call-person", saying: "You").waitForExistence(timeout: patience),
            "the person is among them")
        keep("in the call")
    }

    /// What is said about the sound of this Mac lies over the title. It goes by itself, but for what
    /// the person can do something about.
    private func closeTheNews() {
        guard named("outcome").exists else { return }
        keep("news about the call")
        if app.buttons["outcome-settings"].exists { app.buttons["outcome-close"].tap() }
        XCTAssert(named("outcome").waitForNonExistence(timeout: patience), "the news goes away")
    }

    private func makeSomebodyQuieter() throws {
        try see("somebody talks", row("call-person", saying: Self.talker, "speaking"))
        row("call-person", saying: Self.talker).tap()
        let volume = app.sliders["call-person-volume"]
        try see("volume of a person", volume)
        volume.adjust(toNormalizedSliderPosition: 0.25)
        turn("call-person-mute", to: "1")
        named("call-person-profile").tap()
        try see("profile inside the panel", named("copy-username"))
        closePanel()

        named("call-people").tap()
        try see("everybody in the call", row("call-person-row", saying: Self.quiet))
        closePanel()
    }

    private func turnTheSoundOffAndOn() throws {
        named("call-sound").tap()
        try see("sound of the call", named("call-sound-switch"))
        turn("call-sound-switch", to: "0")
        closePanel()
        let microphone = named("call-microphone")
        expect("without sound nobody is heard") { microphone.label == "Turn on microphone" }
        keep("sound off")
        microphone.tap()
        expect("the sound comes back with the microphone") {
            microphone.label == "Turn off microphone"
        }
    }

    /// What to look at in the pictures: the row grows out of the pill and lies over the messages, and
    /// folds into the title while something is written.
    private func readAndWriteMeanwhile() throws {
        app.buttons["Chat"].firstMatch.tap()
        try see("messages of the voice channel, with the call", named("call-row"))
        write("Be right there", in: named("message"))
        try see("call folded into the title", named("call-capsule"))
        named("call-capsule").tap()
        try see("call shown again", named("call-row"))
        named("call-row").tap()
        try see("what can be done about the call", named("call-open"))
        named("call-open").tap()
        try see("back at the call", named("call-leave"))
        XCTAssert(
            named("call-row").waitForNonExistence(timeout: patience),
            "the page of the call needs no row")
    }

    /// The list under the pill starts lower while there is a row, and nothing lies under it.
    private func leaveFromChats() throws {
        named("back").tap()
        try see(
            "channels during the call",
            row("channel-row", saying: LoopbackServer.voiceChannel, "You are here"))
        XCTAssertGreaterThanOrEqual(
            named("channel-row").frame.minY, named("call-row").frame.maxY, "the list starts below")

        named("you").tap()
        try see("call folded into the title of a page", named("call-capsule"))
        named("call-capsule").tap()
        try see("call shown again on a page", named("call-row"))
        named("back").tap()
        try see("channels again", named("channel-row"))

        named("call-leave").tap()
        try see("way back into the call", named("call-again"))
        app.tabBars.firstMatch.buttons["Direct"].tap()
        XCTAssert(
            named("call-over").waitForNonExistence(timeout: patience),
            "whoever goes on does not read it any more")
        keep("direct after the call")
    }

    /// The middle of the row is its name, which turns nothing.
    private func turn(_ identifier: String, to value: String) {
        let control = app.switches[identifier].firstMatch
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        expect("\(identifier) is \(value)") { control.value as? String == value }
    }
}
