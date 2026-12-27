//! A person records voice messages: with a tap and a second one, whose end they cut off, with a finger
//! that stays, and one that they walk away from. Then they turn the microphone beside the field off.
//!
//! A shared Mac may have no microphone. The journey then sees what Papo says about it, and goes on.

import XCTest

@MainActor final class VoiceMessageTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testVoiceMessagesAreRecordedAndSent() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("microphone beside the empty field", named("record"))
        XCTAssertEqual(named("record").label, "Record a voice message")
        named("record").tap()
        allowTheMicrophone()

        if try recordWithTaps() {
            try cutItsEndOff()
            try sendIt()
            try recordWhileHolding()
            try walkAway()
        }
        try turnItOff()
    }

    /// False where nothing can be recorded, which Papo says then.
    private func recordWithTaps() throws -> Bool {
        // The first tap ever only brings iOS's question.
        if !comes(named("recorder"), or: named("recording-problem"), within: 5) {
            named("record").tap()
        }
        XCTAssert(
            comes(named("recorder"), or: named("recording-problem"), within: patience),
            "it records or says why not")
        keep("the microphone was pressed")
        guard named("recorder").exists else { return false }

        let isSecondsLong = NSPredicate(
            format: "label MATCHES %@", "Recording, [0-9]+:(0[2-9]|[1-5][0-9])")
        let clock = app.descendants(matching: .any).matching(identifier: "recorder")
            .matching(isSecondsLong).firstMatch
        guard comes(clock, or: named("recording-problem"), within: patience), clock.exists else {
            keep("the microphone gave nothing")
            return false
        }
        keep("recording")
        XCTAssertFalse(named("attach").isEnabled, "no file is picked meanwhile")
        XCTAssertFalse(named("message").exists, "the recording is in the field's place")
        named("stop-recording").tap()
        XCTAssert(
            row("attachment", saying: "Audio, ", "second").waitForExistence(timeout: patience),
            "the recording is drawn, with its length")
        try see("recording in the message", tile(0))
        return true
    }

    private func cutItsEndOff() throws {
        XCTAssert(
            tile(0).wait(for: \.isEnabled, toEqual: true, timeout: patience), "it can be opened")
        tile(0).tap()
        try see("options of the recording", named("edit-attachment"))
        named("edit-attachment").tap()
        try see("whole recording", named("trim-end"))
        XCTAssertFalse(named("trim-note").label.contains("→"), "nothing is cut yet")

        let end = named("trim-end").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        end.press(forDuration: 0.1, thenDragTo: end.withOffset(CGVector(dx: -110, dy: 0)))
        expect("the end is cut off") { self.named("trim-note").label.contains("→") }
        keep("end cut off")
        XCTAssert(
            named("play-kept").wait(for: \.isEnabled, toEqual: true, timeout: patience),
            "the kept part can be heard")
        named("play-kept").tap()
        keep("kept part plays")
        XCTAssert(
            app.buttons["Play the kept part"].waitForExistence(timeout: patience),
            "it stops at the end")

        let note = named("trim-note").label
        try see("times of the kept part", named("trim-start-field"))
        write("0:00.3", in: named("trim-start-field"))
        keep("start typed")
        app.typeText("\n")
        expect("the typed start counts") { self.named("trim-note").label != note }
        keep("start cut off")
        named("save-edit").tap()
        XCTAssert(named("trim-end").waitForNonExistence(timeout: patience), "the editor closes")
        named("apply-options").tap()
        XCTAssert(
            named("apply-options").waitForNonExistence(timeout: patience), "the panel closes")
        try see("cut recording in the message", tile(0))
        XCTAssert(tile(0).label.contains("Trimmed"), "the tile says that it is cut")
    }

    private func sendIt() throws {
        named("send").tap()
        XCTAssert(tile(0).waitForNonExistence(timeout: patience), "it went off")
        XCTAssert(
            named("send-state").waitForNonExistence(timeout: patience), "the message arrives")
        // Its file comes back from the server, and this iPhone says that it plays it.
        XCTAssert(
            comes(named("play-sound"), or: named("sound-refused"), within: patience),
            "iOS answers for the recording")
        keep("voice message with its player")
        XCTAssertFalse(named("sound-refused").exists, "an iPhone plays what an iPhone recorded")
        if named("play-sound").exists {
            named("play-sound").tap()
            keep("voice message plays")
        }
    }

    private func recordWhileHolding() throws {
        try see("microphone once more", named("record"))
        named("record").press(forDuration: 3)
        try see("recorded while the finger stayed", tile(0))
        XCTAssertFalse(named("recorder").exists, "it ended with the finger")
        named("remove-attachment").tap()
        XCTAssert(tile(0).waitForNonExistence(timeout: patience), "it is taken out")
    }

    private func walkAway() throws {
        named("record").tap()
        XCTAssert(named("recorder").waitForExistence(timeout: patience), "it records again")
        Thread.sleep(forTimeInterval: 2)
        named("back").tap()
        // The news goes by itself after two seconds, so a slow Mac can miss it. The recording tells as well.
        _ = named("outcome").waitForExistence(timeout: 5)
        keep("news that it was kept")
        XCTAssert(named("outcome").waitForNonExistence(timeout: patience), "the news goes away")
        try see("channels after walking away", named("channel-row"))
        named("channel-row").tap()
        try see("the recording was kept", tile(0))
        named("remove-attachment").tap()
        XCTAssert(tile(0).waitForNonExistence(timeout: patience), "it is taken out as well")
    }

    private func turnItOff() throws {
        named("back").tap()
        try see("your picture in the pill", named("you"))
        named("you").tap()
        try see("you", row("settings-place", saying: "Conversations"))
        row("settings-place", saying: "Conversations").tap()
        let offers = app.switches["Voice messages, The mic beside an empty message field"]
        try see("voice messages are on", offers)
        XCTAssertEqual(offers.value as? String, "1", "they are on at first")
        // The middle of its row is its name, which turns nothing.
        offers.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        expect("they are off") { offers.value as? String == "0" }
        keep("voice messages are off")
        named("back").tap()
        XCTAssert(row("settings-place", saying: "General").waitForExistence(timeout: patience))
        named("back").tap()

        try see("channels again", named("channel-row"))
        named("channel-row").tap()
        try see("field without a microphone", named("message"))
        XCTAssertFalse(named("record").exists, "nothing offers to record")
    }

    /// Waits until one of the two is there.
    private func comes(
        _ one: XCUIElement, or other: XCUIElement, within seconds: TimeInterval
    ) -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if one.exists || other.exists { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }
}
