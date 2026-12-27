//! Where a dropped row goes, on a list without a server.

import PapoFFI
import Testing

@testable import PapoModel

/// `a`, the category `B` with `b1` and `b2`, the empty category `C`, and `d`.
@Suite struct ChannelMoveTests {
    private let channels = [
        item("a"), item("B", .category), item("b1", in: "B"), item("b2", in: "B"),
        item("C", .category), item("d"),
    ]

    private var rows: [ListedChannel] { channels.listed }

    /// The rows afterwards, with the category of each channel that has one.
    private func after(_ move: ChannelMove?) -> [String]? {
        move.map { move in
            channels.moving(move).listed.map { row in
                [row.category?.id, row.id].compactMap(\.self).joined(separator: "/")
            }
        }
    }

    @Test func everyRowIsListedWithEmptyCategoriesToo() {
        #expect(rows.map(\.id) == ["a", "B", "b1", "b2", "C", "d"])
        #expect(rows.map { $0.category?.id } == [nil, nil, "B", "B", nil, nil])
    }

    @Test func aRowDroppedWhereItIsStaysThere() {
        for index in rows.indices {
            #expect(rows.move(from: index, to: index) == nil)
            #expect(rows.move(from: index, to: index + 1) == nil)
        }
    }

    @Test func aChannelIsInTheCategoryOfTheRowAbove() {
        #expect(after(rows.move(from: 0, to: 2)) == ["B", "B/a", "B/b1", "B/b2", "C", "d"])
        #expect(after(rows.move(from: 0, to: 4)) == ["B", "B/b1", "B/b2", "B/a", "C", "d"])
        #expect(after(rows.move(from: 0, to: 5)) == ["B", "B/b1", "B/b2", "C", "C/a", "d"])
    }

    @Test func aChannelLeavesItsCategoryUnderAChannelWithoutOne() {
        #expect(after(rows.move(from: 2, to: 1)) == ["a", "b1", "B", "B/b2", "C", "d"])
        #expect(after(rows.move(from: 3, to: 0)) == ["b2", "a", "B", "B/b1", "C", "d"])
        #expect(after(rows.move(from: 2, to: 6)) == ["a", "B", "B/b2", "C", "d", "b1"])
    }

    @Test func aCategoryGoesBehindTheOneItIsDroppedInto() {
        #expect(after(rows.move(from: 4, to: 3)) == nil)
        #expect(after(rows.move(from: 4, to: 0)) == ["C", "a", "B", "B/b1", "B/b2", "d"])
        #expect(after(rows.move(from: 1, to: 6)) == ["a", "C", "d", "B", "B/b1", "B/b2"])
        #expect(after(rows.move(from: 1, to: 5)) == ["a", "C", "B", "B/b1", "B/b2", "d"])
    }

    @Test func aCategoryDroppedAmongItsOwnChannelsStays() {
        #expect(rows.move(from: 1, to: 3) == nil)
        #expect(rows.move(from: 1, to: 4) == nil)
    }

    @Test func stepsGoOneRowForAChannelAndPastAWholeCategoryForACategory() {
        #expect(after(rows.move("a", .down)) == ["B", "B/a", "B/b1", "B/b2", "C", "d"])
        #expect(after(rows.move("b1", .up)) == ["a", "b1", "B", "B/b2", "C", "d"])
        #expect(after(rows.move("d", .up)) == ["a", "B", "B/b1", "B/b2", "B/d", "C"])
        #expect(after(rows.move("C", .up)) == ["a", "C", "B", "B/b1", "B/b2", "d"])
        #expect(after(rows.move("B", .down)) == ["a", "C", "B", "B/b1", "B/b2", "d"])
        #expect(rows.move("a", .up) == nil)
        #expect(rows.move("d", .down) == nil)
    }

    @Test func aChosenCategoryPutsAChannelBehindItsOthers() {
        #expect(after(rows.move("a", into: "B")) == ["B", "B/b1", "B/b2", "B/a", "C", "d"])
        #expect(after(rows.move("a", into: "C")) == ["B", "B/b1", "B/b2", "C", "C/a", "d"])
        #expect(after(rows.move("b1", into: nil)) == ["a", "B", "B/b2", "b1", "C", "d"])
        #expect(rows.move("b1", into: "B") == nil)
        #expect(rows.move("a", into: nil) == nil)
    }

    @Test func aMoveBesideAChannelThatIsGoneChangesNothing() {
        let move = ChannelMove(
            channelId: "a", categoryId: nil, neighbour: .after(channelId: "gone"))
        #expect(channels.moving(move) == channels)
    }
}

private func item(
    _ id: String, _ kind: FfiChannelKind = .text, in category: String? = nil
) -> FfiChannelItem {
    FfiChannelItem(
        id: id, name: id, kind: kind, position: nil, parentId: category, topic: nil,
        createdAt: nil, unread: nil, badges: nil, notify: nil)
}
