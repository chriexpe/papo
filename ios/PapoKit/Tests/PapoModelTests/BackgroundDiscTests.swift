//! Where the background colours lie on the disc, and what fingers and buttons do to them.

import PapoFFI
import PapoModel
import Testing

struct BackgroundDiscTests {
    @Test func aPlaceAndItsColourAreEachOthers() {
        for place in [
            DiscPlace(x: 0.5, y: 0), DiscPlace(x: 0, y: -0.4), DiscPlace(x: -0.3, y: 0.3),
        ] {
            let again = DiscPlace(of: place.colour)
            #expect(abs(again.x - place.x) < 1e-4 && abs(again.y - place.y) < 1e-4)
        }
        // Up is a quarter of the way round, and past the edge is the edge.
        #expect(abs(DiscPlace(x: 0, y: -3).colour.hueDegrees - 90) < 1e-3)
        #expect(DiscPlace(x: 0, y: -3).colour.vividness == 1)
    }

    @Test func aFingerTakesHoldOfTheColourUnderItAndMovesIt() {
        var disc = BackgroundDisc(presetBackground(preset: .ink))
        disc.press(at: DiscPlace(of: disc.background.colours[0]))
        #expect(disc.background.colours.count == 1)
        disc.move(to: DiscPlace(x: 1, y: 0))
        #expect(disc.background.colours == [FfiBackgroundColour(hueDegrees: 0, vividness: 1)])
    }

    @Test func aFingerElsewhereAddsAColourWhileThereIsRoom() {
        var disc = BackgroundDisc(presetBackground(preset: .ink))
        disc.press(at: DiscPlace(x: 0.9, y: 0))
        disc.press(at: DiscPlace(x: 0, y: -0.9))
        #expect(disc.background.colours.count == 3)
        #expect(disc.selected == 2)
        #expect(!disc.mayAdd)
        // With three, the nearest one comes.
        disc.press(at: DiscPlace(x: 0.6, y: 0.1))
        #expect(disc.background.colours.count == 3)
        #expect(disc.selected == 1)
    }

    @Test func theFirstColourOnAPlainBackgroundHasAnEffect() {
        var disc = BackgroundDisc(presetBackground(preset: .neutral))
        #expect(!disc.mayRemove)
        disc.add()
        #expect(disc.background == defaultBackground())
        disc.add()
        #expect(disc.background.colours[1].hueDegrees == 75)
    }

    @Test func removingTakesTheSelectedOne() {
        var disc = BackgroundDisc(presetBackground(preset: .aurora))
        let colours = disc.background.colours
        disc.set(colours[1], at: 1)
        disc.remove()
        #expect(disc.background.colours == [colours[0], colours[2]])
        disc.remove()
        disc.remove()
        disc.remove()
        #expect(disc.background.colours.isEmpty)
    }

    @Test func harmonyKeepsTheFirstColourAndChangesEachTime() {
        var disc = BackgroundDisc(presetBackground(preset: .ink))
        let first = disc.background.colours[0]
        disc.harmonise()
        let one = disc.background
        disc.harmonise()
        #expect(disc.background != one)
        #expect(disc.background.colours[0] == first)
    }
}
