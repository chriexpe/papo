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

    func closePanel() {
        named("panel-close").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
    }
}
