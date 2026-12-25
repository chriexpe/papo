//! A person looks at a message with several pictures: at its album, then at one after another in the
//! viewer, closer and uncovered, and keeps one of them.

import PapoFFI
import UIKit
import XCTest

@MainActor final class PicturesTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAnAlbumIsLookedThroughAndAPictureSaved() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        try await server.receivePictures(Self.pictures())

        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("album, the third covered", named("album-rest"))
        expectAboveTheField(named("album-rest"))

        picture(2, in: "message-picture").tap()
        try see("second picture", picture(2, in: "viewer-picture"))
        XCTAssert(caption("2 of 6").waitForExistence(timeout: patience), "it says which it is")
        lookCloser(at: picture(2, in: "viewer-picture"))

        app.swipeLeft()
        XCTAssert(caption("3 of 6").waitForExistence(timeout: patience), "a swipe goes on")
        let uncover = named("viewer-note").buttons.firstMatch
        try see("third picture, covered", uncover)
        XCTAssertFalse(named("viewer-save").isEnabled, "nobody saves what they have not seen")
        uncover.tap()
        try see("third picture, uncovered", picture(3, in: "viewer-picture"))
        picture(3, in: "viewer-picture").swipeDown()
        expectClosed("a pull down closes the viewer")
        try see("album, the third uncovered", picture(3, in: "message-picture"))

        named("album-rest").tap()
        XCTAssert(caption("5 of 6").waitForExistence(timeout: patience), "the first without a cell")
        try see("fifth picture", picture(5, in: "viewer-picture"))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25)).tap()
        expectClosed("a tap beside the picture closes the viewer")

        picture(1, in: "message-picture").tap()
        try see("first picture", named("viewer-save"))
        saveIt()
        named("viewer-share").tap()
        // Apple's own, whose parts are named differently from one iOS to the next.
        XCTAssert(
            named("viewer-close").wait(for: \.isHittable, toEqual: false, timeout: patience),
            "a sheet comes over the viewer")
        keep("share sheet")
    }

    /// With a double tap and with two fingers, and back each time.
    private func lookCloser(at picture: XCUIElement) {
        let whole = picture.frame.width
        app.doubleTap()
        expect("a double tap enlarges") { picture.frame.width > whole * 1.5 }
        keep("enlarged by a double tap")
        app.doubleTap()
        expect("another one makes it whole") { picture.frame.width < whole * 1.1 }
        app.pinch(withScale: 2, velocity: 1)
        expect("two fingers enlarge") { picture.frame.width > whole * 1.2 }
        keep("enlarged by two fingers")
        app.doubleTap()
        expect("a double tap makes that whole too") { picture.frame.width < whole * 1.1 }
    }

    private func saveIt() {
        named("viewer-save").tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons["Allow"]
        XCTAssert(allow.waitForExistence(timeout: patience), "iOS asks for the photos")
        keep("may it add to the photos")
        allow.tap()
        XCTAssert(
            named("viewer-save").wait(for: \.isEnabled, toEqual: true, timeout: patience),
            "saving ends")
        // The news goes by itself after two seconds; a problem would stay.
        keep("saved")
        XCTAssertFalse(named("outcome-close").exists, "the picture is saved")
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

    private func expectClosed(_ why: String) {
        XCTAssert(named("viewer-close").waitForNonExistence(timeout: patience), why)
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
