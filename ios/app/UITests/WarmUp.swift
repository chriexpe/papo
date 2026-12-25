//! Not a journey: it opens the app and the keyboard once. The first test after a Simulator's start can
//! need longer for a look at the screen than XCTest waits, and then everything after that look fails.
//! So the script runs this one first and does not mind how it ends.

import XCTest

@MainActor final class WarmUp: Journey {
    func testTheAppOpens() {
        app.launch()
        let field = named("server-address")
        guard field.waitForExistence(timeout: patience) else { return }
        field.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: patience)
    }
}
