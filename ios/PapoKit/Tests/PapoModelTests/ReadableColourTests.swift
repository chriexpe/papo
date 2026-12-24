import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ReadableColourTests {
    private let dark = FfiRgb(red: 0x1F, green: 0x22, blue: 0x26)
    private let white = FfiRgb(red: 255, green: 255, blue: 255)
    private let black = FfiRgb(red: 0, green: 0, blue: 0)

    @Test func aColourThatCanBeReadStaysAsItIs() {
        let light = FfiRgb(red: 0x7C, green: 0xB7, blue: 0xFF)
        #expect(light.readable(on: [dark], contrast: 4.5) == light)
    }

    @Test func aColourTooCloseToTheBackgroundMovesAwayFromIt() {
        let navy = FfiRgb(red: 0, green: 0, blue: 0x80)
        let onDark = navy.readable(on: [dark], contrast: 4.5)
        #expect(onDark != navy && onDark != white)
        #expect(onDark.blue > onDark.red && onDark.blue > onDark.green)
        #expect(onDark.readable(on: [dark], contrast: 4.5) == onDark)

        let yellow = FfiRgb(red: 255, green: 255, blue: 0)
        let onWhite = yellow.readable(on: [white], contrast: 4.5)
        #expect(onWhite != yellow && onWhite != black)
        #expect(onWhite.red > onWhite.blue && onWhite.green > onWhite.blue)
        #expect(onWhite.readable(on: [white], contrast: 4.5) == onWhite)
    }

    @Test func blackAndWhiteAreWhereItEnds() {
        #expect(black.readable(on: [black], contrast: 21) == white)
        #expect(white.readable(on: [white], contrast: 21) == black)
        #expect(black.readable(on: [], contrast: 4.5) == black)
    }
}
