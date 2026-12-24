import Testing

@testable import PapoModel

@Suite struct AccountEntryTests {
    private func entry(_ username: String, _ password: String, isNew: Bool) -> AccountEntry {
        var entry = AccountEntry(username: username, isNew: isNew)
        entry.password = password
        return entry
    }

    @Test func signingInNeedsSomethingInBothFields() {
        #expect(entry("  ", "x", isNew: false).incomplete == .username)
        #expect(entry("a", "", isNew: false).incomplete == .password)
        #expect(entry("a", "x", isNew: false).incomplete == nil)
    }

    @Test func aNewAccountMeetsTheServersRules() {
        #expect(entry(" ab ", "Secret-Enough-1", isNew: true).incomplete == .username)
        #expect(entry("abc", "secret-enough-1", isNew: true).incomplete == .password)
        #expect(entry("abc", "Secret1!", isNew: true).incomplete == nil)
    }

    @Test func theUsernameIsSentWithoutTheSpaceAKeyboardAdds() {
        #expect(entry("ana ", "", isNew: false).trimmedUsername == "ana")
    }

    @Test func bothFieldsAreCutAsServersCount() {
        // One letter to a person, two for a server.
        let accented = "e\u{301}"
        var entry = entry(
            String(repeating: accented, count: 9), String(repeating: "x", count: 65), isNew: false)
        entry.keepToLimits()
        #expect(entry.username == String(repeating: accented, count: 8))
        #expect(entry.password.count == 64)
    }

    @Test func whatFitsStaysAsItIs() {
        let before = entry("sixteen-letters-", "Secret-Enough-1", isNew: false)
        var after = before
        after.keepToLimits()
        #expect(after == before)
    }
}
