//! Which theme is drawn when, and that every choice about the look outlives the app.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

struct AppearanceTests {
    @Test func followsTheIPhoneUntilAThemeIsChosen() {
        var appearance = Appearance()
        #expect(appearance.theme(inTheDark: true) == .graphite)
        #expect(appearance.theme(inTheDark: false) == .light)
        appearance.byNight = .oled
        appearance.byDay = .softLight
        #expect(appearance.theme(inTheDark: true) == .oled)
        #expect(appearance.theme(inTheDark: false) == .softLight)
    }

    @Test func aPageThatIsAlwaysDarkHasADarkThemeAlsoWhenALightOneIsChosen() {
        var appearance = Appearance()
        appearance.byNight = .oled
        appearance.theme = .softLight
        #expect(appearance.theme(inTheDark: false) == .softLight)
        #expect(appearance.theme(inTheDark: true) == .oled)
        appearance.theme = .graphite
        #expect(appearance.theme(inTheDark: true) == .graphite)
    }

    @Test func everyChoiceIsReadAsItWasStored() throws {
        var appearance = Appearance()
        appearance.theme = .oled
        appearance.byDay = .softLight
        appearance.byNight = .oled
        appearance.accent = .pink
        appearance.background = presetBackground(preset: .aurora)
        appearance.highlightHues = FfiHighlightHues(
            mentionDegrees: 25, everyoneDegrees: 52, replyDegrees: 320)
        #expect(try read(appearance.stored) == appearance)
        appearance.theme = nil
        #expect(try read(appearance.stored) == appearance)
    }

    @Test func whatIsMissingOrBrokenKeepsItsDefault() {
        #expect(Appearance(stored: [:]) == Appearance())
        let broken: [String: Any] = [
            "theme": "sepia", "byDay": "oled", "byNight": "light", "accent": 3,
            "background": "blue", "strength": "much", "mentionHue": [1.0],
        ]
        #expect(Appearance(stored: broken) == Appearance())
    }

    @Test func theDefaultsAreTheColoursOfTheApprovedDesign() {
        let dark = FfiPhoneLook(choice: Appearance().choice(inTheDark: true)).palette()
        #expect(dark.content == FfiRgb(red: 0x1F, green: 0x22, blue: 0x26))
        #expect(dark.tile == FfiRgb(red: 0x2B, green: 0x2F, blue: 0x34))
        let light = FfiPhoneLook(choice: Appearance().choice(inTheDark: false)).palette()
        #expect(light.content == FfiRgb(red: 0xFF, green: 0xFF, blue: 0xFF))
        #expect(light.sidebar == [FfiRgb(red: 0xF4, green: 0xF6, blue: 0xF9)])
    }

    /// Through a property list, as in the iPhone's storage.
    private func read(_ stored: [String: Any]) throws -> Appearance {
        let data = try PropertyListSerialization.data(
            fromPropertyList: stored, format: .binary, options: 0)
        let list = try PropertyListSerialization.propertyList(from: data, format: nil)
        return Appearance(stored: try #require(list as? [String: Any]))
    }
}
