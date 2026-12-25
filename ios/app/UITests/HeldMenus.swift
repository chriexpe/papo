//! The menu that opens when a message is held, for the journeys that choose something in it.

import XCTest

extension Journey {
    /// Where a finger holds a message by its words. On a wide iPhone their middle is a link.
    static let beginningOfWords = CGVector(dx: 0.1, dy: 0.15)

    /// Holds `element` until its menu is there and `choice` in it, in the middle or at `place`, a part
    /// of its width and height. A busy Mac can miss a hold, so there are three. Says whether it came.
    func hold(
        _ element: XCUIElement, at place: CGVector? = nil, for choice: XCUIElement
    ) -> Bool {
        for attempt in 1...3 {
            if let place {
                element.coordinate(withNormalizedOffset: place).press(forDuration: 1)
            } else {
                element.press(forDuration: 1)
            }
            if choice.waitForExistence(timeout: 10) { return true }
            keep("no menu after hold \(attempt)")
        }
        return false
    }

    /// Chooses `name` in the menu of `message`, held as `hold` does, and keeps how the menu looked.
    /// Without it the journey ends here.
    func choose(
        _ name: String, in stop: String, of message: XCUIElement, at place: CGVector? = nil
    ) throws {
        let choice = app.buttons[name]
        XCTAssert(hold(message, at: place, for: choice), "\(stop) opens")
        try see(stop, choice)
        choice.tap()
        XCTAssert(choice.waitForNonExistence(timeout: patience), "\(stop) closes")
    }
}
