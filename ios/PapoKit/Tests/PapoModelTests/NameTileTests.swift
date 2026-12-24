import Testing

@testable import PapoModel

@Suite struct NameTileTests {
    @Test(arguments: [
        ("Priya", "P"), ("Priya da Silva", "PD"), ("  élan  vital ", "ÉV"), ("🥕 garden", "🥕G"),
        ("", ""),
    ])
    func aTileShowsTheFirstLettersOfTwoWords(name: String, initials: String) {
        #expect(NameTile(name).initials == initials)
    }

    /// Their hashes in Java: 3301, 65490 and the lowest number there is.
    @Test(arguments: [("gl", 1), ("ￒ", 0), ("polygenelubricants", 0)])
    func aNameAlwaysGetsTheSameColour(name: String, colour: Int) {
        #expect(NameTile(name).colour == colour)
    }
}
