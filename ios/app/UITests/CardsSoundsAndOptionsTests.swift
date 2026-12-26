//! A person reads the cards of links that others sent, listens to their sounds, and then sends a photo
//! covered, without its metadata and under another name. The names of the pictures say what this iPhone
//! does with a recording of Papo's.

import PapoFFI
import XCTest

@MainActor final class CardsSoundsAndOptionsTests: Journey {
    private let song = "Song.m4a"
    private let recording = "audio_20261203_141502.ogg"

    /// Needs a device on which the app has saved nothing yet.
    func testCardsAreReadSoundsArePlayedAndAPhotoGoesOutCovered() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))

        await lookAtCards(from: server)
        try await server.receiveSounds()
        try listen()
        try sendAPhotoCovered()
        lookForSharing()
    }

    // MARK: Cards

    /// Never touches a card itself, which asks whether to leave the app for the page.
    private func lookAtCards(from server: LoopbackServer) async {
        await goOn { try await lookAtAPost(from: server) }
        await goOn { try await readALongPost(from: server) }
        await goOn { try await playAClip(from: server) }
        await goOn { try await lookAtOtherPages(from: server) }
    }

    /// One card that never comes says nothing about the next one, or about sounds and photos.
    private func goOn(after part: () async throws -> Void) async {
        do {
            try await part()
        } catch {
            XCTFail("\(error)")
            if named("panel-close").exists { named("panel-close").tap() }
        }
    }

    private func lookAtAPost(from server: LoopbackServer) async throws {
        try await server.receiveLink(
            to: .quotingPost,
            pictures: [
                .drawn(1, .systemTeal), .drawn(2, .systemIndigo), .drawn(3, .systemOrange),
            ])
        let post = card(of: "Harbour Notes")
        XCTAssert(post.waitForExistence(timeout: patience), "a post has a card")
        let height = post.frame.height
        let last = app.descendants(matching: .any).matching(identifier: "message-picture")
            .matching(NSPredicate(format: "label == %@", "Image 3 of 3")).firstMatch
        XCTAssert(last.waitForExistence(timeout: patience), "its pictures arrive")
        XCTAssert(abs(post.frame.height - height) < 1, "the card has its height before they do")
        keep("post with pictures and a quote")
        expectAboveTheField(post)
    }

    private func readALongPost(from server: LoopbackServer) async throws {
        let tall = CGSize(width: 450, height: 800)
        try await server.receiveLink(
            to: .post, pictures: [.drawn(4, .systemPink, size: tall)])
        try see("long post beside its picture", named("read-more"))
        named("read-more").tap()
        try see("all of the post", named("copy-card-text"))
        for way in ["Copy text", "Copy link", "Open in browser"] {
            let button = app.buttons[way].firstMatch
            XCTAssert(
                button.exists && app.frame.contains(button.frame), "\(way) has room in the bar")
            XCTAssertEqual(
                button.frame.midY, named("panel-close").frame.midY, accuracy: 4,
                "\(way) is beside the way out")
        }
        app.swipeUp()
        keep("end of the post")
        named("panel-close").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
    }

    private func playAClip(from server: LoopbackServer) async throws {
        try await server.receiveLink(to: .clip, pictures: [.drawn(5, .systemGreen)])
        let clip = named("card-clip")
        XCTAssert(clip.waitForExistence(timeout: patience), "a post with a clip has a card")
        keep("post with a clip")
        // XCTest never called it touchable on iOS 26, though it was on the screen and in the tree. Why is
        // not known. This touches the screen in that place, as a finger does.
        clip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let plays = named("video-playing").waitForExistence(timeout: patience)
        keep("clip playing in its card")
        XCTAssert(plays, "the clip plays")
        // Had the card taken the tap, the question whether to open its page would lie over the rest.
        if !plays, named("confirmation-cancel").exists { named("confirmation-cancel").tap() }
    }

    /// As many at a time as the screen has room for.
    private func lookAtOtherPages(from server: LoopbackServer) async throws {
        try await server.receiveLink(
            to: .communityPost, pictures: [.drawn(6, .systemBrown), .drawn(7, .systemTeal)])
        try await server.receiveLink(to: .track, pictures: [.drawn(8, .systemPurple)])
        lookAt("community's post and track", cards: "The old pier after the storm", "Low Tide")
        try await server.receiveLink(to: .video, pictures: [.drawn(9, .systemRed)])
        try await server.receiveLink(to: .page)
        lookAt("video and register", cards: "How a lock lifts a boat", "Marigold")
        try await server.receiveLink(to: .article, pictures: [.drawn(10, .systemIndigo)])
        lookAt("article", cards: "The lighthouse gets its lamp back")
    }

    private func lookAt(_ stop: String, cards titles: String...) {
        for title in titles {
            XCTAssert(
                card(of: title).waitForExistence(timeout: patience), "\(title) has a card")
        }
        keep(stop)
        if let last = titles.last { expectAboveTheField(card(of: last)) }
    }

    private func card(of title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "link-preview")
            .matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    // MARK: Sounds

    private func listen() throws {
        let sound = app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "identifier == %@ OR identifier == %@", "sound-asking", "sound-player")
            ).firstMatch
        XCTAssert(sound.waitForExistence(timeout: patience), "the sounds arrive")
        let height = sound.frame.height
        XCTAssert(
            named("sound-player").waitForExistence(timeout: patience), "a sound can be played")
        XCTAssert(
            named("sound-asking").waitForNonExistence(timeout: patience),
            "iOS answers for each sound")
        // Every iPhone plays an M4A. What it does with Ogg Opus is for the pictures to tell.
        XCTAssert(player(of: song).exists, "the M4A can be played")
        XCTAssert(
            abs(player(of: song).frame.height - height) < 1,
            "it was as high before iOS answered")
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
        // Twelve seconds are soon over on a slow Mac. When they are already, it stands still there.
        tapWaveform(of: song, at: 0.05)
        let pause = button("pause-sound", of: song)
        if pause.exists { pause.tap() }
        let again = button("play-sound", of: song)
        XCTAssert(again.waitForExistence(timeout: patience), "it stands still again")
        // From a place that is known: it may stand where the next tap leads.
        tapWaveform(of: song, at: 0.05)
        let start = place(in: song)
        tapWaveform(of: song, at: 0.75)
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

    /// `share` is how far along the sound.
    private func tapWaveform(of sound: String, at share: Double) {
        track(of: sound).coordinate(withNormalizedOffset: CGVector(dx: share, dy: 0.4)).tap()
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
        pickFirstPhoto()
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
