import Testing

@testable import PapoModel

@Suite struct ChannelNameEntryTests {
    @Test func aNameIsSavedWithoutTheBlanksAroundIt() {
        var entry = ChannelNameEntry("  orders ")
        #expect(entry.accept(beside: ["menu"]) == "orders")
        #expect(!entry.isTaken)
    }

    @Test func blanksAreNoName() {
        var entry = ChannelNameEntry("  ")
        #expect(entry.accept(beside: []) == nil)
        #expect(!entry.isTaken)
    }

    @Test func aTakenNameIsSaidUntilSomethingElseIsTyped() {
        var entry = ChannelNameEntry("menu")
        #expect(entry.accept(beside: ["menu"]) == nil)
        #expect(entry.isTaken)
        entry.typed = "menus"
        entry.keepToLimit()
        #expect(!entry.isTaken)
        #expect(entry.accept(beside: ["menu"]) == "menus")
    }

    @Test func noMoreIsKeptThanAServerTakes() {
        var entry = ChannelNameEntry(String(repeating: "a", count: 40))
        entry.keepToLimit()
        #expect(entry.typed.count == 32)
    }
}
