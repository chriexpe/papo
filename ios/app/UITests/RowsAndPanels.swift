//! Finding a row by what it says, touching what has no element of its own, and closing a panel, for the
//! journeys that go through lists of people and conversations.

import XCTest

extension Journey {
    /// The first row of this kind that says all of `words`.
    func row(_ identifier: String, saying words: String...) -> XCUIElement {
        let rows = app.descendants(matching: .any).matching(identifier: identifier)
        return words.reduce(rows) { rows, words in
            rows.matching(NSPredicate(format: "label CONTAINS %@", words))
        }.firstMatch
    }

    /// Touches a place that has no element of its own, in points from the upper left corner of
    /// `element`.
    func tap(_ element: XCUIElement, right: CGFloat, down: CGFloat) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: right, dy: down)).tap()
    }

    func closePanel() {
        named("panel-close").tap()
        XCTAssert(
            named("panel-close").waitForNonExistence(timeout: patience), "the panel closes")
    }
}
