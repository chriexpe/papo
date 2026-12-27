//! Finding a row by what it says, touching what has no element of its own, turning a switch, and closing
//! a panel, for the journeys that go through lists.

import XCTest

extension Journey {
    /// The first row of this kind that says all of `words`.
    func row(_ identifier: String, saying words: String...) -> XCUIElement {
        let rows = app.descendants(matching: .any).matching(identifier: identifier)
        return words.reduce(rows) { rows, words in
            rows.matching(NSPredicate(format: "label CONTAINS %@", words))
        }.firstMatch
    }

    /// The first one of this kind that VoiceOver calls exactly `label`.
    func named(_ identifier: String, labelled label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier)
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The one under a message that VoiceOver calls this.
    func reaction(_ name: String) -> XCUIElement { named("reaction", labelled: name) }

    /// Opens a page from the list of the settings, which is longer than a small screen.
    func openPlace(_ name: String, at stop: String) throws {
        let place = row("settings-place", saying: name)
        XCTAssert(
            row("settings-place", saying: "Appearance").waitForExistence(timeout: patience),
            "the list of the settings is there")
        for _ in 1...4 where !place.exists || place.frame.maxY > app.frame.height - 60 {
            app.swipeUp(velocity: .slow)
        }
        try see(stop, place)
        place.tap()
    }

    /// Touches a place that has no element of its own, in points from the upper left corner of
    /// `element`.
    func tap(_ element: XCUIElement, right: CGFloat, down: CGFloat) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: right, dy: down)).tap()
    }

    /// Turns a switch of the settings. The middle of its row is its name, which turns nothing.
    func turn(_ control: XCUIElement, to value: String) {
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        expect("\(control.label) is \(value)") { control.value as? String == value }
    }

    /// Writes something else into a field that has a text.
    func replaceText(of field: XCUIElement, with text: String) {
        field.tap()
        let old = field.value as? String ?? ""
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        app.typeText(text)
    }

    /// Moves the page until `element` is a little below the middle. The finger stands still before it lets
    /// go, so that the page stays there. `isBelow` is where to look for it while its row is too far away
    /// to exist.
    func scroll(to element: XCUIElement, isBelow: Bool = false) {
        let goal = app.frame.height * 0.55
        for _ in 1...12 {
            let way = element.exists ? goal - element.frame.midY : isBelow ? -300 : 300
            if abs(way) < 40 { return }
            let start = app.coordinate(
                withNormalizedOffset: CGVector(dx: 0.5, dy: way > 0 ? 0.3 : 0.65))
            let end = start.withOffset(CGVector(dx: 0, dy: min(max(way, -300), 300)))
            start.press(
                forDuration: 0.05, thenDragTo: end, withVelocity: .default,
                thenHoldForDuration: 0.2)
        }
    }

    func closePanel() {
        named("panel-close").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
    }
}
