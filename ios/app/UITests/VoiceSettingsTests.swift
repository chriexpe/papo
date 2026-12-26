//! A person sets how calls see and hear them: picks a background, tests the camera, the microphone and
//! the speaker, turns to push to talk, finds it all as they left it when the app starts anew, and holds
//! the button in a call. Whether anything is heard is not for here: the Macs that run this may have no
//! microphone and no speaker.

import XCTest

@MainActor final class VoiceSettingsTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testVoiceSettingsAreTestedAndKept() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        server.answerCalls()
        app.launch()
        try signIn(at: server)

        try openVoiceSettings()
        try chooseABackground()
        try testCamera()
        scroll(to: choice("Input mode"), isBelow: true)
        XCTAssert(has("Voice activity", chosen: "Input mode"), "speaking is enough")
        XCTAssertFalse(row("setting-slider", saying: "Release delay").exists)
        try testMicrophone()
        try choosePushToTalk()
        try testSpeaker()
        turn(joinsSilent, to: "1")
        named("back").tap()
        try findTheReleaseDelay()

        app.terminate()
        app.launch()
        try openVoiceSettings()
        expect("the background is kept") { self.backdrop("Dusk").isSelected }
        scroll(to: choice("Input mode"), isBelow: true)
        XCTAssert(has("Push to talk", chosen: "Input mode"), "the mode is kept")
        goToTheEnd()
        try see("kept settings", joinsSilent)
        XCTAssertEqual(joinsSilent.value as? String, "1", "calls still begin without microphone")
        turn(joinsSilent, to: "0")
        try holdToTalkInACall()
    }

    /// Whether the voice goes out is the engine's to say, which may have no microphone here.
    private func holdToTalkInACall() throws {
        named("back").tap()
        try see("you again", row("settings-place", saying: "Voice and video"))
        named("back").tap()
        let channel = row("channel-row", saying: LoopbackServer.voiceChannel)
        try see("channels", channel)
        channel.tap()
        try see("call before joining", named("call-join"))
        named("call-join").tap()
        let button = named("hold-to-talk")
        try see("hold to talk on the page of the call", button)
        XCTAssertLessThan(button.frame.midX, app.frame.midX, "it is on the left")
        XCTAssertLessThanOrEqual(
            button.frame.maxY, named("call-leave").frame.minY, "Leave is not covered")
        button.press(forDuration: 2)
        named("back").tap()
        try see("hold to talk over the channels", button)
        XCTAssertLessThanOrEqual(
            button.frame.maxY, app.tabBars.firstMatch.frame.minY, "the tabs are not covered")
        named("call-leave").tap()
        XCTAssert(button.waitForNonExistence(timeout: patience), "it goes with the call")
    }

    private func openVoiceSettings() throws {
        try see("your picture in the pill", named("you"))
        named("you").tap()
        try see("you", row("settings-place", saying: "Voice and video"))
        row("settings-place", saying: "Voice and video").tap()
        try see("voice and video", named("test-camera"))
    }

    private func chooseABackground() throws {
        let hills = backdrop("Hills")
        try see("backgrounds of the camera", hills)
        expect("there is none at first") { self.backdrop("Off").isSelected }
        hills.tap()
        expect("Hills is chosen") { hills.isSelected && !self.backdrop("Off").isSelected }
        backdrop("Blur").tap()
        let strength = row("setting-slider", saying: "Blur strength")
        XCTAssert(strength.waitForExistence(timeout: patience), "the blur has a strength")
        scroll(to: strength, isBelow: true)
        strength.adjust(toNormalizedSliderPosition: 0.9)
        expect("it is stronger") { strength.value as? String != "55%" }
        keep("a strong blur")
        backdrop("Dusk").tap()
        XCTAssert(strength.waitForNonExistence(timeout: patience), "only the blur has one")
    }

    /// A Mac has no camera for the iPhone it plays.
    private func testCamera() throws {
        let test = named("test-camera")
        if !test.isHittable { scroll(to: test) }
        test.tap()
        allowTheCamera()
        try see("the camera did not start", named("feedback"))
        XCTAssertEqual(test.label.hasPrefix("Test camera"), true, "it can be tried again")
    }

    private func backdrop(_ name: String) -> XCUIElement { named("backdrop", labelled: name) }

    private func testMicrophone() throws {
        let test = named("test-microphone")
        test.tap()
        allowTheMicrophone()
        expect("the test runs", within: patience) { test.label == "Stop the test" }
        Thread.sleep(forTimeInterval: 2)
        keep("microphone is tested")
        test.tap()
        expect("the test is over") { test.label == "Test microphone" }
        XCTAssertFalse(
            row("feedback", saying: "microphone").exists, "nothing went wrong")
    }

    private func choosePushToTalk() throws {
        choose("Push to talk", for: "Input mode")
        let delay = row("setting-slider", saying: "Release delay")
        try see("push to talk", delay)
        delay.adjust(toNormalizedSliderPosition: 0.8)
        expect("the delay is longer") { delay.value as? String != "200 ms" }
        choose("Left", for: "Button side")
        expect("the button goes to the left") { has("Left", chosen: "Button side") }
        keep("button on the left")
    }

    private func testSpeaker() throws {
        goToTheEnd()
        try see("speaker", named("test-sound"))
        named("test-sound").tap()
        keep("test sound")
        try see("calls", joinsSilent)
        XCTAssertEqual(joinsSilent.value as? String, "0", "a call begins with the microphone")
    }

    /// How many rows there are depends on what the engine has on this Mac.
    private func goToTheEnd() {
        for _ in 1...6 where !(joinsSilent.exists && joinsSilent.isHittable) { app.swipeUp() }
    }

    /// It is offered only while its row is there.
    private func findTheReleaseDelay() throws {
        try see("you again", named("settings-search"))
        write("release", in: named("settings-search"))
        let found = row("found-setting", saying: "Release delay")
        try see("found setting", found)
        found.tap()
        try see("the setting that was found", row("setting-slider", saying: "Release delay"))
    }

    private func choose(_ name: String, for setting: String) {
        choice(setting).tap()
        let item = app.buttons[name]
        XCTAssert(item.waitForExistence(timeout: patience), "\(setting) offers \(name)")
        keep("choices of " + setting)
        item.tap()
    }

    /// The row of a setting with a menu, which also says what is chosen.
    private func choice(_ setting: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", setting)).firstMatch
    }

    /// iOS may say it as part of the row's name or as its value.
    private func has(_ name: String, chosen setting: String) -> Bool {
        let row = choice(setting)
        return row.label.contains(name) || (row.value as? String)?.contains(name) == true
    }

    private var joinsSilent: XCUIElement { app.switches["Join with the microphone off"] }
}
