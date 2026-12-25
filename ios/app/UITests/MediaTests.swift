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
        try playTheVideo()
        try lookForAFile()
        // Last, because of what iOS asks then.
        try keepTheVideo()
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
        expect("a double tap enlarges") {
            picture(2, in: "viewer-picture").frame.width > whole * 1.5
        }
        keep("enlarged by a double tap")
        app.doubleTap()
        expect("another one makes it whole") {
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

    private func playTheVideo() throws {
        // It has another identifier before its first picture is there.
        let play = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "video-")).firstMatch
        try see("video", play)
        expectAboveTheField(play)
        XCTAssert(
            named("video-poster").waitForExistence(timeout: patience), "its first picture shows")
        keep("video with its first picture")
        play.tap()
        XCTAssert(named("video-playing").waitForExistence(timeout: patience), "a tap plays it")
        keep("video playing")
        // It is fifteen seconds long, and can stand still for a moment before that.
        expect("it stops at its end") { !named("video-playing").waitForExistence(timeout: 2) }
        XCTAssert(named("video-still").exists, "it stays in its row")
        keep("video at its end")
        fillTheScreen()
    }

    /// With Apple's own button, which goes by itself while a video plays and is named differently from
    /// one iOS to the next. Where it cannot be found, the picture shows what there is.
    private func fillTheScreen() {
        let video = named("video-still")
        let filling = app.buttons
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "full screen")).firstMatch
        if !filling.exists || !filling.isHittable { video.tap() }
        keep("video with its buttons")
        if filling.waitForExistence(timeout: 5) {
            filling.tap()
        } else {
            lookForAnotherWay(from: video)
        }
        let closing = app.buttons
            .matching(
                NSPredicate(format: "label CONTAINS[c] %@ OR label ==[c] 'close'", "full screen")
            ).firstMatch
        _ = closing.waitForExistence(timeout: 10)
        keep("video over the whole screen")
        if closing.exists {
            closing.tap()
        } else if !named("attach").isHittable {
            app.swipeDown()
        }
        XCTAssert(
            named("attach").wait(for: \.isHittable, toEqual: true, timeout: patience),
            "the video goes back into its row")
        keep("video in its row again")
    }

    /// iOS 26 leaves that button out of a small player.
    private func lookForAnotherWay(from video: XCUIElement) {
        let more = app.buttons["Overflow Menu"]
        if more.exists {
            more.tap()
            keep("more controls of the video")
            // Beside the menu, which closes it.
            named("title").tap()
        }
        video.pinch(withScale: 3, velocity: 3)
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

    private func leaveTheBrowser() {
        let cancel = app.buttons
            .matching(NSPredicate(format: "label == %@ OR label == 'Close'", "Cancel")).firstMatch
        if cancel.exists { cancel.tap() } else { app.swipeDown() }
    }

    private func keepTheVideo() throws {
        try choose("Save video", in: "menu of the video", of: named("video-still"))
        allowPhotos()
        // The news goes by itself after two seconds, so a slow Mac can miss it. A problem stays.
        _ = app.staticTexts["Saved to Photos"].waitForExistence(timeout: patience / 3)
        keep("video saved")
        XCTAssertFalse(named("outcome-close").exists, "the video is saved")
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

    /// Waits for something that no element's own waiting covers.
    private func expect(_ what: String, _ isSo: () -> Bool) {
        let end = Date.now.addingTimeInterval(patience)
        while !isSo(), Date.now < end { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssert(isSo(), what)
    }

    /// Six in different colours and shapes, each with its number, drawn here. The third is a spoiler.
    private static func pictures() -> [FfiProofPicture] {
        let colours: [UIColor] = [
            .systemTeal, .systemIndigo, .systemOrange, .systemGreen, .systemPink, .systemBrown,
        ]
        return colours.enumerated().map { index, colour in
            let isTall = index == 3
            let size = CGSize(width: isTall ? 400 : 600, height: isTall ? 600 : 400)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let bytes = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
                colour.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                NSString(string: "\(index + 1)").draw(
                    at: CGPoint(x: 40, y: 20),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: 280), .foregroundColor: UIColor.white,
                    ])
            }
            return FfiProofPicture(
                name: "Picture \(index + 1).png", mimeType: "image/png",
                widthPx: UInt32(size.width), heightPx: UInt32(size.height), spoiler: index == 2,
                bytes: bytes)
        }
    }
}
