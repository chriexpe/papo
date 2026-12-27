//! What the journeys through the app share: signing in on the SDK's own server, touching, writing and
//! waiting. Every stop leaves a picture and its elements, for whoever wants to see how it looked.
//! Nothing here judges that.

import XCTest

@MainActor class Journey: XCTestCase {
    let app = XCUIApplication()
    /// Shared Macs take their time, above all over the first start and the first keyboard.
    let patience: TimeInterval = 90

    func signIn(at server: LoopbackServer) throws {
        try see("no server yet", named("server-address"))
        write(server.address, in: named("server-address"))
        expect("the whole address is there") {
            named("server-address").value as? String == server.address
        }
        keep("address written")
        named("connect").tap()
        try see("server found", named("username"))
        write(LoopbackServer.username, in: named("username"))
        write(LoopbackServer.password, in: named("password"))
        keep("account written")
        // The button may be under the keyboard, whose own does the same.
        app.typeText("\n")
        XCTAssert(
            named("channel-row").waitForExistence(timeout: patience), "the account is let in")
        refuseToSaveThePassword()
        // The news that it worked lies over the title for a moment.
        XCTAssert(named("outcome").waitForNonExistence(timeout: patience), "the news goes away")
    }

    /// iOS asks whether to keep it, inside the app or over it, depending on its version. That can take
    /// a while, and then covers everything until it is answered.
    func refuseToSaveThePassword(within seconds: TimeInterval = 30) {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let refusals = [app, system].map { $0.buttons["Not Now"] }
        let end = Date.now.addingTimeInterval(seconds)
        while Date.now < end {
            if let refusal = refusals.first(where: \.exists) {
                refusal.tap()
                // A tap is lost while the question is still on its way in.
                if refusal.waitForNonExistence(timeout: 5) { return }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    /// The Simulator's keyboard sometimes never comes, and the field loses the focus again after about
    /// twenty seconds. A person would tap once more. The picture tells how often that happens. The tap
    /// is in the middle or at `place`, a part of the field's width and height. For a new password iOS
    /// can offer one of its own in the keyboard's place, until that is closed.
    func write(_ text: String, in field: XCUIElement, at place: CGVector? = nil) {
        func tap() {
            guard let place else { return field.tap() }
            field.coordinate(withNormalizedOffset: place).tap()
        }
        let keyboard = app.keyboards.firstMatch
        tap()
        if !keyboard.waitForExistence(timeout: patience / 3) {
            keep("no keyboard")
            let isOffered = app.buttons["GenerateStrongPasswordButton"].exists
            if isOffered { app.buttons["xmark"].firstMatch.tap() } else { tap() }
        }
        XCTAssert(keyboard.waitForExistence(timeout: patience), "the keyboard opens")
        app.typeText(text)
    }

    /// Waits until `element` can be touched, and keeps what the screen shows by then. Without it the
    /// journey ends here.
    func see(_ stop: String, _ element: XCUIElement) throws {
        guard element.waitForExistence(timeout: patience),
            element.wait(for: \.isHittable, toEqual: true, timeout: patience)
        else {
            keep("instead of " + stop)
            throw NeverCame(stop: stop)
        }
        keep(stop)
    }

    /// One part of a journey whose next parts can be walked without it. When it stops early, the rest
    /// still shows what it has to show.
    func part(_ name: String, _ walk: () async throws -> Void) async {
        do {
            try await walk()
        } catch {
            XCTFail("\(name): \(error)")
        }
    }

    private struct NeverCame: Error {
        let stop: String
    }

    /// The first one with this accessibility identifier.
    func named(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func message(_ beginning: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "message-text")
            .matching(NSPredicate(format: "label BEGINSWITH %@", beginning)).firstMatch
    }

    /// Waits for what no element's own waiting covers, such as a motion.
    func expect(_ what: String, within seconds: TimeInterval = 20, _ isSo: () -> Bool) {
        let end = Date.now.addingTimeInterval(seconds)
        var came = isSo()
        while !came, Date.now < end {
            Thread.sleep(forTimeInterval: 0.5)
            came = isSo()
        }
        // Not asked once more: what moves can look as before by then.
        XCTAssert(came, what)
    }

    /// Checks that the newest message, of which `part` is the lowest part, ends right above the field.
    /// iOS finds one behind the field touchable as well.
    func expectAboveTheField(_ part: XCUIElement) {
        let gap = named("message").frame.minY - part.frame.maxY
        XCTAssert((0...60).contains(gap), "the message ends \(gap) points above the field")
        XCTAssertFalse(named("way-down").exists, "the list is at its end")
    }

    func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
        let elements = XCTAttachment(string: app.debugDescription)
        elements.name = name + " (elements)"
        elements.lifetime = .keepAlways
        add(elements)
    }
}
