import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ChannelSectionsTests {
    @Test func channelsStandUnderTheirCategoryInTheServersOrder() {
        let sections = [
            channel("rules"), category("cooking"), channel("menu", in: "cooking"),
            channel("late", in: nil), channel("prep", in: "cooking"),
        ].sections()
        #expect(sections.map(\.name) == [nil, "cooking", nil])
        #expect(sections.map { $0.channels.map(\.id) } == [["rules"], ["menu", "prep"], ["late"]])
    }

    @Test func anEmptyCategoryIsLeftOutAndPartsNothing() {
        let sections = [channel("one"), category("empty"), channel("two")].sections()
        #expect(sections.map { $0.channels.map(\.id) } == [["one", "two"]])
    }

    @Test func anEmptyCategoryIsThereForWhoeverAsksForIt() {
        let sections = [channel("one"), category("empty"), channel("two")]
            .sections(withEmptyCategories: true)
        #expect(sections.map(\.name) == [nil, "empty", nil])
        #expect(sections.map { $0.channels.map(\.id) } == [["one"], [], ["two"]])
    }

    @Test func aChannelWhoseCategoryIsHiddenStaysWhereItIs() {
        let sections = [channel("one"), channel("orphan", in: "hidden"), channel("two")].sections()
        #expect(sections.map { $0.channels.map(\.id) } == [["one", "orphan", "two"]])
    }

    private func category(_ id: String) -> FfiChannelItem { item(id, .category, nil) }

    private func channel(_ id: String, in category: String? = nil) -> FfiChannelItem {
        item(id, .text, category)
    }

    private func item(_ id: String, _ kind: FfiChannelKind, _ parent: String?) -> FfiChannelItem {
        FfiChannelItem(
            id: id, name: id, kind: kind, position: nil, parentId: parent, topic: nil,
            createdAt: nil, unread: nil, badges: nil, notify: nil)
    }
}
