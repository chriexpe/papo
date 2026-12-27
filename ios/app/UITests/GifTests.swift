//! Somebody sends a GIF, which moves. The person keeps it with its star, finds it among their favorites
//! in the panel over the field, and sends it as an answer, while what they began to write stays.

import PapoFFI
import XCTest

@MainActor final class GifTests: Journey {
    /// Needs a device on which the app has saved nothing yet.
    func testAGifIsKeptAndSentAgain() async throws {
        let server = try LoopbackServer()
        defer { XCTAssertNoThrow(try server.shutDown(), "the server ends") }
        app.launch()
        try signIn(at: server)
        try see("channels", named("channel-row"))
        named("channel-row").tap()
        try see("conversation", message(server.newestMessage))
        try await server.receivePictures([try Self.ball()])
        try see("GIF in a message", gifs.firstMatch)

        try keepTheGif()
        // A hold on the star is a hold on its message.
        try choose("Reply", in: "menu of the star", of: named("gif-star"))
        try see("answering the GIF", named("reply-bar"))
        XCTAssert(favorite.exists, "the hold left the star alone")
        XCTAssert(
            app.keyboards.firstMatch.waitForExistence(timeout: patience), "the keyboard opens")
        app.typeText("Later")
        try sendTheFavorite()
        try lookAtTheOnesSentLately()
        try changeBetweenTheButtons()
        try writeMoreThanALine()
    }

    private func keepTheGif() throws {
        let star = named("gif-star", labelled: "Add to favorites")
        try see("star of the GIF", star)
        let before = gifs.firstMatch.screenshot().pngRepresentation
        // Its images come round every 0.8 seconds, and looks that are as far apart would all meet the
        // same one.
        var pause: TimeInterval = 0
        expect("the GIF moves") {
            pause += 0.1
            Thread.sleep(forTimeInterval: pause)
            return gifs.firstMatch.screenshot().pngRepresentation != before
        }
        star.tap()
        XCTAssert(favorite.waitForExistence(timeout: patience), "the star is on")
        XCTAssertFalse(named("viewer-close").exists, "the picture did not take the tap")
        keep("GIF is a favorite")
    }

    private func sendTheFavorite() throws {
        try openTheGifs()
        try see("favorites in the panel", tile)
        XCTAssert(named("gif-no-search").exists, "a build without a key says so")
        tile.tap()
        XCTAssert(tile.waitForNonExistence(timeout: patience), "a pick closes the panel")
        try see("GIF sent as an answer", named("open-original"))
        XCTAssert(named("reply-bar").waitForNonExistence(timeout: patience), "the reply ends")
        XCTAssert(named("send-state").waitForNonExistence(timeout: patience), "it arrives")
        // This server does not say what kind of file it was given, so the GIF shows as a file.
        try see("GIF arrived", named("message-file"))
        XCTAssertEqual(named("message").value as? String, "Later", "what is written stays")
    }

    private func lookAtTheOnesSentLately() throws {
        try openTheGifs()
        let recent = named("gif-list", labelled: "Recent")
        try see("lists of GIFs", recent)
        recent.tap()
        expect("the other list shows") { recent.isSelected }
        try see("GIFs sent lately", tile)
        named("gifs").tap()
        XCTAssert(tile.waitForNonExistence(timeout: patience), "the panel closes")
    }

    private func changeBetweenTheButtons() throws {
        try openTheGifs()
        named("emoji").tap()
        try see("emoji in the place of the GIFs", named("emoji-search"))
        XCTAssertFalse(tile.exists, "one shows at a time")
        // By its edge, which only a finger finds.
        let edge = named("emoji-search").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: -10))
        edge.press(forDuration: 0.1, thenDragTo: edge.withOffset(CGVector(dx: 0, dy: 260)))
        XCTAssert(
            named("emoji-search").waitForNonExistence(timeout: patience), "pulled down, it closes")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "no keyboard comes in its place")
    }

    private func writeMoreThanALine() throws {
        let (field, button) = (named("message"), named("gifs"))
        XCTAssertLessThan(button.frame.minY, field.frame.maxY, "one line is beside the buttons")
        write(" than the words that fit into one line beside the two buttons", in: field)
        expect("the buttons go under a longer text") {
            button.frame.minY >= field.frame.maxY - 1
        }
        keep("buttons under a longer text")
        XCTAssert(app.keyboards.firstMatch.exists, "the keyboard stays")
    }

    private func openTheGifs() throws {
        named("gifs").tap()
        try see("panel with GIFs", named("gif-list"))
    }

    /// Those in messages.
    private var gifs: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "message-picture")
    }

    private var favorite: XCUIElement { named("gif-star", labelled: "Remove from favorites") }

    private var tile: XCUIElement { named("gif-tile") }

    /// A ball that jumps, in four images.
    private static func ball() throws -> FfiProofPicture {
        FfiProofPicture(
            name: "ball.gif", mimeType: "image/gif", widthPx: 240, heightPx: 160, spoiler: false,
            bytes: try XCTUnwrap(Data(base64Encoded: file)))
    }

    private static let file = """
        R0lGODlh8ACgAIEAABg8bv+MPOvw+AAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAFAAAACwAAAAA8ACgAAAI/wAB\
        CBxIsKDBgwgTKlzIsKHDhxAjSpxIsaLFixgzatzIsaPHjyBDihxJsqTJkyhTqlzJsqXLlzBjypxJs6bNmzhz6tzJ\
        s6fPn0CDCh1KtKjRo0iTKl3KtKnTp1CjSp1KtarVq1izat3KtavXr2DDih1LtqzZs2jTql3Ltq3bt3Djyp1Lt67d\
        u3jz6t3Lt6/fv4ADCx5MuLDhw4gTK17MuLHjx5AjS55MubLly5gza97MubPnz6BDix5NurTp06hTq17NurXr17Bj\
        y55Nu7bt27hz697Nu7fv38CDCx9OvLjx48iTK1/OvLnz59CjS59Ovbr1ygGya98e4PpC7uDBe/8nGL58+evm05+f\
        rr69eOju479nLr/+dvr283dPrr8/8v4AGgfggMQNaOBwBhIYXIIH/sZggg4+qCBvEkJIYYUT6oZhhrht2GBuHnJo\
        W4gBgkhiibediOKIKupnYov2vQijfDLO6F6NNqqHY47m7chjeD7+yF2QQmqnYZHrESnkbkgmqWSOvTU55IVSZudb\
        lftFWSVwUgqHJIJFFvijgFAeZ6NyMOJHonNrwlchdRKiJ6J1Mb4lwJ145qnnnnz26eefgAYq6KB+qkfooYgmquii\
        jDbq6KOQRirppJRWaumlmGaq6aacdurpp6CGKuqopJZq6qmopqrqqqy26uqrsMYQKuustNZq66245qrrrpkGBAAh\
        +QQBFAADACxcADAANwBnAIEYPG7/jDzr8PgAAAAI/wAHCBxIsKDBAQESKlwY4KDDhxAPMpw4MaJFixQzZrzIcaDG\
        jxs7RgRJsqJIiSVTMjxJUKXLhSwRvpzZUCTNmx1v6ryos+fInj4fAg2KcuhOg0aHIk1KVCBTpR6fNpVKlCpQp1aP\
        Zt25tavXr2DDih1LtqzZs2jTql25dqXMtgmxwq35dm1LuHfbFtS71+5StELPQgQ8uCzPsTnDngQbk+TPjzHluk1s\
        MrJcy5cxa94cEYBnzZ4BbA5NWrTI0qEto0bdeTXpmK5jy5Z9crbt26k54t5t+yLv37QhAh/uWjjx47kPIl/+2SDz\
        586fLy8oHfrA6swJYp8ucHv2Ad65h1pHDn68+fPo06tfz769+/fw48ufP7w8/df27zfXjz8/fe38AagfdfdF95+B\
        8T0kn3Hwteaeb+11xF5t6cF2nmrjjYYdZ91Jx6GAxH3o0G8iXiTAiSimKABmAQEAIfkEARQAAwAsXAAQADcAVwCB\
        GDxu/4w86/D4AAAACP8ABwgcSLCgwQEBEipcGOCgw4cQDzKcODGiRYsUM2a8yHGgxo8bO0YESbKiSIklUzI8SVCl\
        y4UsEb6c2VAkzZsdb+q8qLPnyJ4+HwINinLoToNGhyJNSlQgU6UenzaVSpQqUKdWj2bdubWr169gw4odS7as2bNo\
        09L8iXPmSbcyS8ZsmRIryLlFP0bViNfh3b0m+woNaXelYLaGASc8zDOxYsYcHe+FnHOxX8o2MWt2CGDzxc6cAYD2\
        HHo0QdGoSR9ELdog69aqB742PWA2bNW2TeemjXn36d28BQMfPfz24eKgkRuPqTx58+UWn7eW/joi9evYs2vfzr27\
        9+/gw4tNH0++vPnz6NNrr61eucD27tnDHy57vu/69m3/zj+7IP/q/v2XmmsCPvQfRAciaN9n8HXU3knpMWceXuUd\
        Bx5l3222XWzyxcfhfrn1FRAAIfkEARQAAwAsXAAQADcAVwCBGDxu/4w86/D4AAAACP8ABwgcSLCgwQEAEipcCOCg\
        w4cQDzKcODGiRYsUM2a8yHGgxo8bO0YESbKiSIklUzI8SVCly4UsEb6c2VAkzZsdb+q8qLPnyJ4+HwINinLoToNG\
        hyJNSlQgU6UenzaVSpQqUKdWj2bdubWr169gw4odS7as2bNo09L8iXPmSbcyS8ZsmRIryLlFP0bViNfh3b0m+woN\
        aXelYLaGASc8zDOxYsYcHe+FnHOxX8o2MWt2GGDzxc6cA4D2HHo0QdGoSR9ELdog69aqB742PWA2bNW2TeemjXn3\
        6d28BQMfPfz24eKgkRuPqTx58+UWn7eW/joi9evYs2vfzr279+/gw4tNH0++vPnz6NNrr61eucD27tnDHy57vu/6\
        9m3/zj+7IP/q/v2XmmsCPvQfRAciaN9n8HXU3knpMWceXuUdBx5l3222XWzyxcfhfrn1FRAAOw==
        """
}
