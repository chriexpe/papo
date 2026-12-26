//! A person sets how calls hear them: tests the microphone and the speaker, turns to push to talk, and
//! finds it all as they left it when the app starts anew. Whether anything is heard is not for here: the
//! Macs that run this may have no microphone and no speaker.

import XCTest

@MainActor final class VoiceSettingsTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testVoiceSettingsAreTestedAndKept() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        app.launch()
        try signIn(at: server)

        try openVoiceSettings()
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
        XCTAssert(has("Push to talk", chosen: "Input mode"), "the mode is kept")
        goToTheEnd()
        try see("kept settings", joinsSilent)
        XCTAssertEqual(joinsSilent.value as? String, "1", "calls still begin without microphone")
    }

    private func openVoiceSettings() throws {
        try see("your picture in the pill", named("you"))
        named("you").tap()
        try see("you", row("settings-place", saying: "Voice and video"))
        row("settings-place", saying: "Voice and video").tap()
        try see("voice and video", choice("Input mode"))
    }

    private func testMicrophone() throws {
        let test = named("test-microphone")
        test.tap()
        allowTheMicrophone()
        expect("the test runs", within: patience) { test.label == "Stop the test" }
        Thread.sleep(forTimeInterval: 2)
        keep("microphone is tested")
        test.tap()
        expect("the test is over") { test.label == "Test microphone" }
        XCTAssertFalse(named("feedback").exists, "nothing went wrong")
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
        for _ in 1...4 where !(joinsSilent.exists && joinsSilent.isHittable) { app.swipeUp() }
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
