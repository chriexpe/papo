//! A person looks at what others sent: at the pictures of an album, one after another, and at a video,
//! which they play and keep. Then they look for a file to send.

import PapoFFI
import UIKit
import XCTest

@MainActor final class MediaTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testPicturesAndAVideoAreLookedAtAndAFileIsPicked() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.receivePictures(Self.pictures())

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try lookThroughTheAlbum()

        try await server.receiveVideo()
        try await leaveTheVideoFurtherUp(from: server)
        try playTheVideo()
        try lookForAFile()
        // Last, because of what iOS asks then.
        try keepTheVideo()
        try writeWithTheVideo()
    }

    private func lookThroughTheAlbum() throws {
        try see("album, the third covered", named("album-rest"))
        expectAboveTheField(named("album-rest"))
        // The cells are there at once, and what is in them comes later.
        try see("second picture in the album", picture(2, in: "message-picture"))
        picture(2, in: "message-picture").tap()
        try see("second picture", picture(2, in: "viewer-picture"))
        XCTAssert(caption("2 of 6").waitForExistence(timeout: patience), "it says which it is")
        let whole = picture(2, in: "viewer-picture").frame.width
        app.doubleTap()
        expect("a double tap enlarges", within: patience) {
            picture(2, in: "viewer-picture").frame.width > whole * 1.5
        }
        keep("enlarged by a double tap")
        app.doubleTap()
        expect("another one makes it whole", within: patience) {
            picture(2, in: "viewer-picture").frame.width < whole * 1.1
        }

        app.swipeLeft()
        XCTAssert(caption("3 of 6").waitForExistence(timeout: patience), "a swipe goes on")
        let uncover = named("viewer-note").buttons.firstMatch
        try see("third picture, covered", uncover)
        XCTAssertFalse(named("viewer-save").isEnabled, "nobody saves what they have not seen")
        uncover.tap()
        try see("third picture, uncovered", picture(3, in: "viewer-picture"))
        picture(3, in: "viewer-picture").swipeDown()
        XCTAssert(
            named("viewer-close").waitForNonExistence(timeout: patience),
            "a pull down closes the viewer")
        try see("album, the third uncovered", picture(3, in: "message-picture"))
    }

    /// Goes back to it past newer messages. A conversation that opened anew behind the video would be at
    /// the newest again, and a video down there would not tell.
    private func leaveTheVideoFurtherUp(from server: LoopbackServer) async throws {
        // It has another identifier before its first picture is there.
        let play = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "video-")).firstMatch
        try see("video", play)
        expectAboveTheField(play)
        XCTAssert(
            named("video-poster").waitForExistence(timeout: patience), "its first picture shows")
        keep("video with its first picture")

        let newest = try await server.receiveMessages(8)
        try see("newer messages", message(newest))
        scroll(to: play)
        // A row that was far away has forgotten what was uncovered in it.
        let cover = app.buttons["Show media"].firstMatch
        if cover.waitForExistence(timeout: 5) { cover.tap() }
        try see("video with newer messages below it", picture(3, in: "message-picture"))
    }

    private func playTheVideo() throws {
        try see("video to play", named("video-poster"))
        named("video-poster").tap()
        // On a busy Mac it can be over before XCTest looks.
        expect("a tap plays it", within: patience) {
            named("video-playing").exists || named("video-still").exists
        }
        keep("video playing")
        // It is fifteen seconds long, and can stand still for a moment before that.
        expect("it stops at its end", within: patience) {
            !named("video-playing").waitForExistence(timeout: 2)
        }
        XCTAssert(named("video-still").exists, "it stays in its row")
        keep("video at its end")
        fillTheScreen()
    }

    /// With Papo's own button where the row is narrow, and Apple's elsewhere, which is named differently
    /// from one iOS to the next.
    private func fillTheScreen() {
        let video = named("video-still")
        let place = video.frame.midY
        let filling = app.buttons
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "full screen")).firstMatch
        if !filling.exists || !filling.isHittable { video.tap() }
        keep("video with its buttons")
        guard filling.waitForExistence(timeout: patience / 3) else {
            return XCTFail("a button fills the screen")
        }
        filling.tap()
        let attach = named("attach")
        XCTAssert(
            attach.wait(for: \.isHittable, toEqual: false, timeout: patience),
            "the video fills the screen")
        turnThePhone()
        leaveTheWholeScreen()
        expect("the app is upright again, however the phone is held", within: patience) {
            app.frame.height > app.frame.width
        }
        // The next look must not be at a page that is about to turn.
        XCUIDevice.shared.orientation = .portrait
        XCTAssert(
            attach.wait(for: \.isHittable, toEqual: true, timeout: patience),
            "the video goes back into its row")
        expect("the messages are where they were", within: patience) {
            video.exists && abs(video.frame.midY - place) < 30
        }
        XCTAssert(picture(3, in: "message-picture").exists, "what was uncovered stays so")
        keep("video in its row again")
    }

    /// The app itself stays upright, so that only the video can answer to it.
    private func turnThePhone() {
        XCUIDevice.shared.orientation = .landscapeLeft
        expect("the video turns with the phone", within: patience) {
            app.frame.width > app.frame.height
        }
        keep("video across the screen")
    }

    private func leaveTheWholeScreen() {
        // Not the row's own button, which has the same words.
        let closing = app.buttons
            .matching(
                NSPredicate(
                    format: "identifier != %@ AND (label CONTAINS[c] %@ OR label ==[c] 'close')",
                    "video-whole-screen", "full screen")
            ).firstMatch
        func room() -> CGRect? { closing.waitForExistence(timeout: 5) ? closing.frame : nil }
        var button = room()
        keep("video over the whole screen")
        if button == nil {
            // The player hides its buttons after a while.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            button = room()
            keep("buttons over the whole screen")
        }
        guard let button else { return app.swipeDown() }
        // By its place, since it may be hidden again by now.
        let attach = named("attach")
        let place = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: button.midX, dy: button.midY))
        for _ in 1...3 where !attach.isHittable {
            place.tap()
            // Hidden buttons only came back, and are gone again after three seconds.
            if !attach.isHittable, closing.isHittable { place.tap() }
            _ = attach.wait(for: \.isHittable, toEqual: true, timeout: 5)
        }
    }

    private func lookForAFile() throws {
        let attach = named("attach")
        let file = app.buttons["File"]
        XCTAssert(hold(attach, for: file), "the menu opens")
        try see("attach menu", file)
        XCTAssertFalse(app.buttons["Camera"].exists, "the Simulator has no camera")
        XCTAssertLessThan(file.frame.maxY, attach.frame.minY, "the menu lies above the composer")
        file.tap()
        // Apple's own from here on. A Simulator that nobody used has no files.
        XCTAssert(
            attach.wait(for: \.isHittable, toEqual: false, timeout: patience),
            "the file browser opens")
        let some = app.cells
            .matching(NSPredicate(format: "identifier MATCHES %@", ".+, [a-z0-9]{2,5}")).firstMatch
        let hasFiles = some.waitForExistence(timeout: 10)
        // The browser is a program of its own, which can take longer to start than it takes to give up.
        if !hasFiles { _ = wayOutOfTheBrowser.waitForExistence(timeout: patience) }
        keep("file browser")
        if hasFiles {
            some.tap()
            if app.buttons["Open"].exists { app.buttons["Open"].tap() }
        } else {
            leaveTheBrowser()
        }
        try see("after the file browser", attach)
        if hasFiles { try see("file in the message", named("attachment")) }
    }

    private var wayOutOfTheBrowser: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Cancel", "Close"))
            .firstMatch
    }

    private func leaveTheBrowser() {
        if wayOutOfTheBrowser.exists { wayOutOfTheBrowser.tap() } else { app.swipeDown() }
    }

    private func keepTheVideo() throws {
        try choose("Save video", in: "menu of the video", of: named("video-still"))
        allowPhotos()
        // The news goes by itself after two seconds, so a slow Mac can miss it. A problem stays.
        _ = app.staticTexts["Saved to Photos"].waitForExistence(timeout: patience / 3)
        keep("video saved")
        XCTAssertFalse(named("outcome-close").exists, "the video is saved")
    }

    /// The one that was just saved. The file that was picked before lies beside it.
    private func writeWithTheVideo() throws {
        try openPhotoPanel()
        let video = app.images.matching(NSPredicate(format: "label BEGINSWITH %@", "Video,"))
            .firstMatch
        XCTAssert(video.waitForExistence(timeout: patience), "the picker shows the video")
        video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        try see("video picked", named("add-photos"))
        named("add-photos").tap()
        XCTAssert(
            row("attachment", saying: "Video, ", "second").waitForExistence(timeout: patience),
            "the video shows its first picture, with its length")
        try see("video in the message", named("attachment"))
    }

    private var isSaved: Bool { app.staticTexts["Saved to Photos"].exists }

    /// iOS asks only as long as nobody has answered on this device.
    private func allowPhotos() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The other one is "Don’t Allow", with a curly apostrophe or a straight one.
        let allow = system.alerts.buttons
            .matching(NSPredicate(format: "NOT label BEGINSWITH %@", "Don")).firstMatch
        let end = Date.now.addingTimeInterval(patience)
        while Date.now < end, !isSaved, !named("outcome-close").exists {
            if allow.exists {
                keep("may it add to the photos")
                return allow.tap()
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// The picture at this place, counted from one, in a row or in the viewer.
    private func picture(_ number: Int, in identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label == %@", "Image \(number) of 6")).firstMatch
    }

    private func caption(_ end: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "viewer-caption")
            .matching(NSPredicate(format: "label ENDSWITH %@", end)).firstMatch
    }

    /// Six in different colours and shapes, each with its number, drawn here. The third is a spoiler.
    private static func pictures() -> [FfiProofPicture] {
        let colours: [UIColor] = [
            .systemTeal, .systemIndigo, .systemOrange, .systemGreen, .systemPink, .systemBrown,
        ]
        return colours.enumerated().map { index, colour in
            .drawn(
                index + 1, colour,
                size: index == 3
                    ? CGSize(width: 400, height: 600) : CGSize(width: 600, height: 400),
                spoiler: index == 2)
        }
    }
}
