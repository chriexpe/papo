//! Making Papo one's own: a theme, colours and larger text show at once on the page where they are
//! chosen, and the messages of a conversation follow.

import UIKit
import XCTest

@MainActor final class LookTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testTheLookIsChosenAndConversationsFollow() throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        app.launch()
        try signIn(at: server)

        try see("your picture in the pill", named("you"))
        named("you").tap()
        try see("you", row("settings-place", saying: "Appearance"))
        row("settings-place", saying: "Appearance").tap()
        try see("appearance", named("sample"))
        try chooseThemes()
        choosePink()
        try mixABackground()
        try bringMessagesCloser()
        makeTextLarger()

        named("back").tap()
        try see("you again", row("settings-place", saying: "Appearance"))
        named("back").tap()
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        let newest = message(server.newestMessage)
        try see("conversation without pictures of people", newest)
        XCTAssertLessThan(newest.frame.minX, 40, "the words begin where the pictures were")
    }

    private func chooseThemes() throws {
        try pick("OLED", in: "Follow the system")
        expect("the ground is black") { brightnessBesideTheRows() < 0.02 }
        keep("OLED")
        try pick("Soft light", in: "OLED")
        expect("the ground is light") { brightnessBesideTheRows() > 0.8 }
        keep("soft light")
    }

    private func choosePink() {
        let pink = named("swatch", labelled: "Pink")
        pink.tap()
        expect("pink is chosen") { pink.isSelected }
        keep("pink")
    }

    private func mixABackground() throws {
        app.buttons.containing("Background colour").tap()
        let field = named("background-field")
        try see("background colour", field)
        row("background-preset", saying: "Moss").tap()
        keep("ready-made background")
        let middle = field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        middle.press(
            forDuration: 0.1,
            thenDragTo: field.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        try see("a second colour", app.descendants(matching: .any)["Colour 2"].firstMatch)
        named("back").tap()
        try see("appearance with a background of one’s own", app.buttons.containing("Custom"))
    }

    private func bringMessagesCloser() throws {
        try pick("Extra compact", in: "Normal")
        keep("messages closer together")
    }

    private func makeTextLarger() {
        let slider = app.sliders["text-size"]
        if !slider.isHittable { app.swipeUp() }
        let title = named("settings-title").frame.height
        slider.adjust(toNormalizedSliderPosition: 1)
        expect("the text is larger") { named("settings-title").frame.height > title }
        keep("larger text")
    }

    /// Opens the menu of the row that shows `now`, and takes `choice` in it.
    private func pick(_ choice: String, in now: String) throws {
        let row = app.buttons.containing(now)
        // On the smallest iPhone it is further down.
        if !row.isHittable || row.frame.maxY > app.frame.height - 60 { app.swipeUp() }
        row.tap()
        try see("choices with " + choice, app.buttons[choice])
        app.buttons[choice].tap()
        XCTAssert(app.buttons.containing(choice).waitForExistence(timeout: patience), choice)
    }

    /// From 0 to 1, of the screen between its edge and the rows, halfway down.
    private func brightnessBesideTheRows() -> CGFloat {
        let screen = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let spot = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format)
            .image { _ in
                let corner = CGPoint(x: -6, y: -screen.size.height / 2)
                screen.draw(in: CGRect(origin: corner, size: screen.size))
            }
        guard let spot = spot.cgImage else { return 0 }
        var grey: UInt8 = 0
        withUnsafeMutableBytes(of: &grey) { byte in
            CGContext(
                data: byte.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )?.draw(spot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return CGFloat(grey) / 255
    }
}

extension XCUIElementQuery {
    /// The first one that VoiceOver calls something with `words` in it.
    fileprivate func containing(_ words: String) -> XCUIElement {
        matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }
}
