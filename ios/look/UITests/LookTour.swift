//! Walks through the demo the way a finger would, for the screen recording, and keeps a picture and
//! the elements of each stop. It also fails when the swipe back or the tab bar misbehaves under the
//! custom pill, or when a menu covers the pill it was opened from.

import XCTest

@MainActor final class LookTour: XCTestCase {
    private let app = XCUIApplication()
    /// Between a menu and its pill: eight points, less what rounding to pixels can take.
    private let gap: CGFloat = 7

    nonisolated override func setUp() {
        continueAfterFailure = true
    }

    func testTour() {
        app.launch()
        rest(1.5)
        keep("chats")
        XCTAssertGreaterThan(
            app.images["search"].firstMatch.frame.width, 0, "the app has its icons")
        // The Simulator takes seconds over its first keyboard. Here they do not spoil the chat's.
        app.textFields.firstMatch.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssert(keyboard.waitForExistence(timeout: 15), "searching opens the keyboard")
        rest(1)
        keep("search")
        app.typeText("\n")
        XCTAssert(keyboard.waitForNonExistence(timeout: 5), "Return closes the keyboard")
        rest(0.6)

        let bar = app.tabBars.firstMatch
        XCTAssert(bar.waitForExistence(timeout: 5))
        point(in: bar, 0.12).press(
            forDuration: 0.3, thenDragTo: point(in: bar, 0.88), withVelocity: .slow,
            thenHoldForDuration: 0.4)
        rest(0.8)
        keep("servers")
        bar.buttons["Activity"].tap()
        rest(0.8)
        keep("activity")
        bar.buttons["Direct"].tap()
        rest(0.8)
        keep("direct")
        bar.buttons["Chats"].tap()
        rest(0.8)

        app.buttons["call"].tap()
        rest(1)
        keep("call-actions")
        app.buttons["call"].tap()
        rest(0.6)
        app.buttons["Leave the call"].tap()
        rest(1)
        keep("call-left")
        app.buttons["Rejoin"].tap()
        rest(0.8)
        // The call's row ends six points below its buttons.
        let pillEnd = app.buttons["Leave the call"].frame.maxY + 6
        app.buttons["server-options"].tap()
        rest(1.2)
        keep("server-menu")
        let menuStart = menu.frame.minY
        XCTAssertGreaterThanOrEqual(
            menuStart, pillEnd + gap, "the server's menu opens a gap below the whole pill")
        point(in: app, 0.9, 0.85).tap()
        rest(0.8)
        row("tonight").press(forDuration: 0.9)
        rest(1)
        keep("channel-menu")
        point(in: app, 0.9, 0.08).tap()
        rest(0.8)

        settings(bar)
        conversation(bar)
        panels()
    }

    /// The last picture must look like the first: the system's look is back after another theme.
    func testTheme() {
        app.launch()
        rest(1.5)
        app.buttons["You"].tap()
        rest(1)
        row("Appearance").tap()
        rest(1)
        keep("theme-start")
        for theme in ["Light", "Graphite", "Follow the system"] {
            row("Theme").tap()
            rest(1)
            app.buttons[theme].firstMatch.tap()
            rest(1.2)
            keep("theme-\(theme)")
        }
    }

    private func settings(_ bar: XCUIElement) {
        app.buttons["You"].tap()
        rest(1)
        keep("you")
        row("Appearance").tap()
        rest(1)
        keep("appearance")
        swipeBack()
        keep("back-to-you")
        XCTAssert(row("Appearance").isHittable, "a setting goes back to You")
        swipeBack(from: 0.3)
        XCTAssert(bar.isHittable, "a swipe from mid-screen goes back too")
        // Nothing to go back to, on the empty half of a first screen. What opens next shows that the
        // app still answers.
        bar.buttons["Direct"].tap()
        rest(0.8)
        swipeBack(at: 0.7)
        bar.buttons["Chats"].tap()
        rest(0.8)
    }

    /// The panels at the bottom, all opened from a conversation.
    private func panels() {
        row("tonight").tap()
        rest(1.2)
        app.buttons["Community members"].tap()
        rest(1.2)
        keep("people")
        app.buttons["person-Mara Quill"].tap()
        rest(1)
        keep("profile")
        app.buttons["Close"].firstMatch.tap()
        rest(0.8)
        app.buttons["Pinned messages"].tap()
        rest(1.2)
        keep("pins")
        app.buttons["Close"].firstMatch.tap()
        XCTAssert(
            app.buttons["Close"].firstMatch.waitForNonExistence(timeout: 5), "the panel closes")
        rest(0.8)
        hold("Yes, leaving at six.", at: 1.5, toSee: "Delete message")
        app.buttons["Delete message"].tap()
        rest(1.2)
        keep("delete")
        XCTAssert(app.buttons["Cancel"].isHittable, "deleting asks first")
        app.buttons["Cancel"].tap()
        rest(0.8)
        app.buttons["Community members"].tap()
        rest(1.2)
        app.buttons["person-Rowan Vale"].tap()
        rest(1)
        row("You and settings").tap()
        rest(1.6)
        keep("you-from-profile")
        XCTAssert(row("Appearance").isHittable, "your own profile leads to You")
    }

    private func conversation(_ bar: XCUIElement) {
        row("tonight").tap()
        rest(1.2)
        keep("conversation")
        expectNewestAboveComposer("on opening")
        XCTAssertFalse(bar.isHittable, "the tab bar stays away inside a conversation")
        app.buttons["title"].tap()
        rest(0.8)
        keep("topic")
        app.buttons["title"].tap()
        rest(0.6)
        // The call's row reaches below the bar that it belongs to, and has to take taps there.
        app.buttons["call"].tap()
        rest(1)
        keep("call-actions-in-chat")
        XCTAssert(app.buttons["Camera"].isHittable, "the call opens its actions inside a chat")
        expectNewestAboveComposer("under the call's actions")
        app.buttons["call"].tap()
        rest(0.6)

        app.buttons["Go to the oldest unread message"].tap()
        rest(2.2)
        keep("oldest-skipped")
        XCTAssert(app.staticTexts["Tart or sorbet?"].isHittable, "the hourglass goes to the oldest")
        XCTAssert(app.buttons["Show the call"].exists, "the call folds while older ones are read")
        let place = app.staticTexts["Tart or sorbet?"].frame.minY
        app.buttons["title"].tap()
        rest(0.8)
        keep("topic-over-older")
        XCTAssertEqual(
            app.staticTexts["Tart or sorbet?"].frame.minY, place, accuracy: 1,
            "the topic opens over the messages and does not move them")
        app.buttons["title"].tap()
        rest(0.6)
        app.swipeUp(velocity: .slow)
        rest(1)
        keep("catching-up")
        app.buttons["Latest messages"].tap()
        rest(1.4)
        keep("newest")
        expectNewestAboveComposer("back at the newest message")
        XCTAssert(app.buttons["Leave the call"].exists, "the call unfolds at the newest message")
        // A little up and back again with the finger, past the point where the call folds.
        drag(from: 0.4, to: 0.55)
        drag(from: 0.55, to: 0.35)
        rest(0.8)
        keep("newest-by-finger")
        expectNewestAboveComposer("back with the finger")
        XCTAssert(app.buttons["Leave the call"].exists, "the call unfolds for a finger too")
        hold("Save me three for the tart.", toSee: "View reactions")
        keep("message-menu")
        let picker = app.buttons["More emoji"]
        XCTAssert(picker.isHittable, "the emoji picker's button can be tapped")
        XCTAssertLessThanOrEqual(
            picker.frame.maxX, menu.frame.maxX, "the emoji picker's button is in the menu")
        point(in: app, 0.9, 0.1).tap()
        rest(0.8)
        let photos = app.buttons["Photos and videos"].firstMatch
        let composerStart = photos.frame.minY
        photos.press(forDuration: 0.9)
        rest(1)
        keep("attach-menu")
        // The menu's own frame goes on below what it shows, so its end is the last row's, with as
        // much empty glass as there is above the first row.
        let inset = app.buttons["File"].frame.minY - menu.frame.minY
        let menuEnd = app.buttons["Embed"].frame.maxY + inset
        XCTAssertLessThanOrEqual(
            menuEnd, composerStart - gap, "the sources open a gap above the composer")
        point(in: app, 0.9, 0.2).tap()
        rest(0.8)
        field.tap()
        rest(1.2)
        keep("typing")
        expectNewestAboveComposer("while typing")
        XCTAssert(app.buttons["Show the call"].exists, "the call folds while typing")
        app.typeText("Bring the big pot, the lids, both ladles and the long spoon please")
        rest(0.8)
        keep("long-draft")
        expectNewestAboveComposer("while the draft grows")
        // Down into the keyboard, which goes along with the finger.
        drag(from: 0.3, to: 0.95)
        rest(0.5)
        keep("keyboard-gone")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "a swipe down puts the keyboard away")

        swipeBack()
        keep("after-swipe-back")
        XCTAssert(app.buttons["server-options"].isHittable, "the swipe from the edge goes back")
        XCTAssert(bar.isHittable, "the tab bar comes back with it")
    }

    /// From the last line of the newest message to the field, whose top rises as the draft grows.
    private func expectNewestAboveComposer(_ moment: String) {
        let end = app.staticTexts["Do we need the second burner?"].firstMatch.frame.maxY
        XCTAssertEqual(field.frame.minY - end, 46, accuracy: 2, "the newest message \(moment)")
    }

    private var field: XCUIElement {
        app.descendants(matching: .any)["message"].firstMatch
    }

    /// An open menu. None of the tour's places has another collection view while one is open.
    private var menu: XCUIElement { app.collectionViews.firstMatch }

    /// A row is one button, named by all of its text.
    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func drag(from start: CGFloat, to end: CGFloat) {
        point(in: app, 0.6, start).press(
            forDuration: 0.05, thenDragTo: point(in: app, 0.6, end))
        rest(0.7)
    }

    /// Slowly: a busy Simulator misses most of a quick one, and iOS then takes it back.
    private func swipeBack(from start: CGFloat = 0.005, at height: CGFloat = 0.5) {
        point(in: app, start, height).press(
            forDuration: 0.05, thenDragTo: point(in: app, 0.95, height), withVelocity: .slow,
            thenHoldForDuration: 0.1)
        rest(1.2)
    }

    /// Opens a message's menu. On a busy Simulator a hold can pass unnoticed, so it gets three tries,
    /// and the pictures named `no-menu` tell how many it took. The first is `x` widths of the text
    /// from its start: over 1 is beside it, on the empty rest of its line. The others are on the text.
    private func hold(_ message: String, at x: CGFloat = 0.5, toSee item: String) {
        for attempt in 1...3 {
            point(in: app.staticTexts[message], attempt == 1 ? x : 0.5).press(forDuration: 1.2)
            if app.buttons[item].waitForExistence(timeout: 3) {
                rest(1)
                return
            }
            keep("no-menu-\(attempt)")
        }
        XCTFail("holding “\(message)” opens its menu")
    }

    private func point(in element: XCUIElement, _ x: CGFloat, _ y: CGFloat = 0.5)
        -> XCUICoordinate
    {
        element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        let elements = XCTAttachment(string: app.debugDescription)
        elements.name = name + "-elements"
        elements.lifetime = .keepAlways
        add(elements)
    }

    /// Long enough for a spring to end, so the recording shows it.
    private func rest(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }
}
