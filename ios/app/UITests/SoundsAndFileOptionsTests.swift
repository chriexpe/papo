//! A person listens to what others sent, and then sends a photo covered, without its metadata and under
//! another name. The names of the pictures say what this iPhone does with a recording of Papo's.

import XCTest

@MainActor final class SoundsAndFileOptionsTests: Journey {
    private let song = "Song.m4a"
    private let recording = "audio_20261203_141502.ogg"

    /// Needs a device on which the app has saved nothing yet.
    func testSoundsArePlayedAndAPhotoGoesOutCovered() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))

        try await server.receiveSounds()
        try listen()
        try sendAPhotoCovered()
        lookForSharing()
    }

    // MARK: Sounds

    private func listen() throws {
        XCTAssert(
            named("sound-player").waitForExistence(timeout: patience), "a sound can be played")
        XCTAssert(
            named("sound-asking").waitForNonExistence(timeout: patience),
            "iOS answers for each sound")
        // Every iPhone plays an M4A. What it does with Ogg Opus is for the pictures to tell.
        XCTAssert(player(of: song).exists, "the M4A can be played")
        let takesRecording = player(of: recording).exists
        if takesRecording {
            keep("sounds, Ogg Opus has a player")
            expectAboveTheField(player(of: recording))
        } else if named("sound-refused").exists {
            keep("sounds, Ogg Opus refused by iOS")
            expectAboveTheField(named("sound-refused"))
        } else {
            keep("sounds, no answer about Ogg Opus")
        }

        let goesOn = try play(song)
        XCTAssert(goesOn, "the song goes on")
        // Twelve seconds can be over by now on a slow Mac.
        let pause = button("pause-sound", of: song)
        if pause.exists { pause.tap() }
        let again = button("play-sound", of: song)
        XCTAssert(again.waitForExistence(timeout: patience), "it stands still again")
        let start = place(in: song)
        track(of: song).coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.4)).tap()
        XCTAssert(changes(from: start, in: song), "a tap in the waveform goes there")
        keep("song paused near its end")

        guard takesRecording else { return }
        let isHeard = try play(recording)
        if !isHeard { keep("Ogg Opus does not go on") }
    }

    /// Says whether it moves soon.
    private func play(_ sound: String) throws -> Bool {
        let start = place(in: sound)
        let play = button("play-sound", of: sound)
        try see("\(sound) to play", play)
        play.tap()
        guard changes(from: start, in: sound) else { return false }
        keep("\(sound) playing")
        return true
    }

    private func player(of sound: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "sound-player")
            .matching(NSPredicate(format: "label ENDSWITH %@", sound)).firstMatch
    }

    private func button(_ identifier: String, of sound: String) -> XCUIElement {
        player(of: sound).buttons[identifier]
    }

    /// The waveform with the times under it.
    private func track(of sound: String) -> XCUIElement {
        player(of: sound).descendants(matching: .any)["sound-place"].firstMatch
    }

    /// As VoiceOver says it.
    private func place(in sound: String) -> String { track(of: sound).value as? String ?? "" }

    private func changes(from start: String, in sound: String) -> Bool {
        let end = Date.now.addingTimeInterval(patience / 3)
        // One that iOS refuses after all becomes a file.
        while Date.now < end, player(of: sound).exists {
            if place(in: sound) != start { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    /// Last, because the menu stays open: what it opens is Apple's, which another process draws.
    private func lookForSharing() {
        let share = app.buttons["Share audio files"]
        // On the name, beside everything that answers to a tap.
        let name = CGVector(dx: 0.6, dy: 0.18)
        XCTAssert(hold(player(of: song), at: name, for: share), "the sounds can be shared")
        keep("menu of the sounds")
    }

    // MARK: A photo and its options

    private func sendAPhotoCovered() throws {
        try openPhotoPanel()
        pickPhoto(0)
        try see("photo picked", named("add-photos"))
        named("add-photos").tap()
        try see("photo in the message", tile(0))
        XCTAssert(
            tile(0).wait(for: \.isEnabled, toEqual: true, timeout: patience), "the photo is there")
        tile(0).tap()

        try see("options of the photo", named("file-name"))
        write("Terrace", in: named("file-name"))
        keep("another name written")
        app.typeText("\n")
        try see("switches", named("remove-metadata"))
        turnOn("spoiler")
        XCTAssert(fileName.contains("Terrace"), "the name is what was written")
        turnOn("remove-metadata")
        let first = fileName
        XCTAssertFalse(first.contains("Terrace"), "the name goes with the metadata")
        named("random-name").tap()
        let drawn = fileName
        XCTAssertNotEqual(drawn, first, "a tap draws another name")
        keep("covered and without metadata")
        named("apply-options").tap()
        XCTAssert(
            named("apply-options").waitForNonExistence(timeout: patience), "the panel closes")

        try see("photo with its marks", tile(0))
        for mark in [drawn, "Spoiler", "Without metadata"] {
            XCTAssert(tile(0).label.contains(mark), "the tile says \(mark)")
        }
        named("send").tap()
        // This server does not say what kind of file it was given, so the photo shows as a file.
        try see("covered photo arrived", named("message-file"))
        XCTAssert(
            named("message-file").staticTexts["Spoiler"].exists, "others see it covered as well")
    }

    /// What the field says, without the ending.
    private var fileName: String { named("file-name").value as? String ?? "" }

    /// A tap on the words does nothing, as everywhere on an iPhone.
    private func turnOn(_ identifier: String) {
        let field = app.switches[identifier].firstMatch
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let end = Date.now.addingTimeInterval(patience / 3)
        while field.value as? String != "1", Date.now < end {
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertEqual(field.value as? String, "1", "\(identifier) is on")
    }
}
