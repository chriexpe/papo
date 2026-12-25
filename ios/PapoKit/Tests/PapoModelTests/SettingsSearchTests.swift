//! The search of the settings finds a row by any of its words.

import PapoModel
import Testing

struct SettingsSearchTests {
    private let texts = ["Conversas", "Ampulheta das não lidas"]

    @Test(arguments: ["", "  ", "ampulheta", "NAO", "conversas lidas"])
    func finds(query: String) { #expect(settingMatches(query, in: texts)) }

    @Test(arguments: ["idioma", "conversas idioma"])
    func leavesOut(query: String) { #expect(!settingMatches(query, in: texts)) }
}
