//! How a journey keeps a video that it was sent, and finds it again in Apple's photo picker.

import XCTest

extension Journey {
    /// With the menu of its row. XCTest can say of a video right over the field that nobody could touch
    /// it, so this touches the middle of its picture without asking.
    func keepTheVideo(_ video: XCUIElement) throws {
        try choose(
            "Save video", in: "menu of the video", of: video, at: CGVector(dx: 0.5, dy: 0.5))
        allowPhotos()
        // The news goes by itself after two seconds, so a slow Mac can miss it. A problem stays.
        _ = app.staticTexts["Saved to Photos"].waitForExistence(timeout: patience / 3)
        keep("video saved")
        XCTAssertFalse(named("outcome-close").exists, "the video is saved")
    }

    /// The one that was just saved.
    func writeWithTheVideo() throws {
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
}
