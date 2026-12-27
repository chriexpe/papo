//! Apple's photo picker inside the app's panel, and the files that come from it, for the journeys that
//! send some.

import XCTest

extension Journey {
    /// Opens the panel over the whole screen. At half height the picker's own buttons can lie over the
    /// first photos.
    func openPhotoPanel() throws {
        named("attach").tap()
        try see("photo panel", named("panel-close"))
        XCTAssert(photo(0).waitForExistence(timeout: patience), "the picker shows photos")
        // A busy Mac can miss the pull.
        for _ in 1...3 where !panelIsWhole {
            app.navigationBars["Photos and videos"]
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(
                    forDuration: 0.1,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        }
        keep("photos to pick from")
    }

    private var panelIsWhole: Bool {
        app.buttons["Sheet Grabber"].value as? String == "Expanded"
    }

    /// One in Apple's picker. Another journey leaves a video there, which is none.
    private func photo(_ index: Int) -> XCUIElement {
        app.images.matching(NSPredicate(format: "label BEGINSWITH %@", "Photo,"))
            .element(boundBy: index)
    }

    /// iOS 26 can call the photos untouchable although nothing covers them: another process draws them.
    func pickPhoto(_ index: Int) {
        photo(index).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// The video that is first of all. iOS can go on giving what is in the left column the place it had
    /// before the panel went up, and the one beside it is in the same row.
    func pickFirstVideo() {
        let video = app.images.matching(NSPredicate(format: "label BEGINSWITH %@", "Video,"))
            .firstMatch
        XCTAssert(video.waitForExistence(timeout: patience), "the picker shows the video")
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: video.frame.midX, dy: photo(0).frame.midY)).tap()
    }

    /// Any but the second one. The button that takes the picked photos is there with the first of them.
    /// The picker can miss a tap while the panel is still on its way up, and iOS can go on giving the
    /// photos of a whole column the place they had before that. Then another one is tapped.
    func pickFirstPhoto() {
        for index in [0, 2, 4] where !named("add-photos").exists {
            pickPhoto(index)
            _ = named("add-photos").waitForExistence(timeout: 10)
        }
    }

    /// Takes one from Apple's own page, which closes with it, until `next` is there. It can miss a tap
    /// as the panel does.
    func takePhoto(until next: XCUIElement) {
        XCTAssert(photo(0).waitForExistence(timeout: patience), "the picker shows photos")
        keep("a photo to take")
        for index in [0, 2, 4] where !next.exists && photo(index).exists {
            pickPhoto(index)
            _ = next.waitForExistence(timeout: 20)
        }
    }

    /// A file of the message being written.
    func tile(_ index: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "attachment").element(boundBy: index)
    }
}
