import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ListChangesTests {
    /// Carries out the steps as a collection view does: what goes counts before the step, what comes
    /// counts after it. Nil when that does not lead to the rows that a step promises.
    private func list(_ before: [ListRow], after steps: [ListChanges.Step]) -> [TimelineRowID]? {
        var ids = before.map(\.row.id)
        for step in steps {
            for index in step.removed.reversed() { ids.remove(at: index) }
            for index in step.inserted { ids.insert(step.rows[index].row.id, at: index) }
            guard ids == step.rows.map(\.row.id) else { return nil }
        }
        return ids
    }

    private func messages(_ names: String) -> [TimelineRow] {
        names.map { TimelineRow(id: .message(String($0)), content: .marker) }
    }

    private func drawn(_ rows: [TimelineRow]) -> [ListRow] {
        rows.map { ListRow(row: $0, continuesGroup: false, showsNewLine: false) }
    }

    @Test func aNewMessageOnlyComesInBelow() throws {
        let rows = messages("abc")
        let after = rows + messages("d")
        let changes = try #require(
            ListChanges(from: drawn(rows), to: drawn(after), visible: 1..<3))
        let step = try #require(changes.steps.first)
        #expect(changes.steps.count == 1)
        #expect(step.inserted == [3])
        #expect(!step.isAboveReader)
        #expect(step.isArrival)
        #expect(step.kept == 2)
    }

    @Test func aPageOfHistoryTakesThePlaceOfItsLoadingRowAboveTheReader() throws {
        let rows = messages("xyz")
        let loading = TimelineRow(id: .loading(.older), content: .marker)
        let before = drawn([loading] + rows)
        let after = drawn(messages("abcd") + rows)
        // The loading row shows as well.
        let changes = try #require(ListChanges(from: before, to: after, visible: 0..<4))
        let step = try #require(changes.steps.first)
        #expect(changes.steps.count == 1)
        #expect(step.removed == [0])
        #expect(step.inserted == [0, 1, 2, 3])
        #expect(step.isAboveReader)
        #expect(step.kept == 6)
        #expect(list(before, after: changes.steps) == after.map(\.row.id))
    }

    @Test func aSentMessageTakesThePlaceOfItsUnsentRowBelowTheReader() throws {
        let rows = messages("ab")
        let unsent = TimelineRow(id: .unsent("1"), content: .marker)
        let before = drawn(rows + [unsent])
        let after = drawn(rows + messages("c"))
        let changes = try #require(ListChanges(from: before, to: after, visible: 0..<3))
        let step = try #require(changes.steps.first)
        #expect(changes.steps.count == 1)
        #expect(step.removed == [2])
        #expect(step.inserted == [2])
        #expect(!step.isAboveReader)
        #expect(!step.isArrival, "it takes a place that was there")
        #expect(step.kept == 1, "the unsent row is gone, so the message above it stays in place")
    }

    @Test func changesOnBothSidesOfTheReaderAreStepsOfTheirOwn() throws {
        let rows = messages("bcde")
        let before = drawn(rows)
        let after = drawn(messages("a") + rows[..<3] + messages("fg"))
        let changes = try #require(ListChanges(from: before, to: after, visible: 1..<3))
        #expect(changes.steps.map(\.isAboveReader) == [true, false])
        #expect(changes.steps.map(\.kept) == [3, 3])
        #expect(changes.steps[1].removed == [4], "counted after the first step")
        #expect(list(before, after: changes.steps) == after.map(\.row.id))
    }

    @Test func onlyRowsThatLookDifferentAreDrawnAgain() throws {
        let rows = messages("abcd")
        var edited = rows
        edited[1] = messages("b")[0]
        var after = drawn(edited)
        after[3] = ListRow(row: rows[3], continuesGroup: true, showsNewLine: false)
        let changes = try #require(
            ListChanges(from: drawn(rows), to: after, visible: 0..<3))
        #expect(changes.steps.map(\.redrawn) == [[1], [3]])
        #expect(changes.steps.allSatisfy { $0.removed.isEmpty && $0.inserted.isEmpty })
        #expect(changes.steps[1].rows[3].continuesGroup)
        #expect(ListChanges(from: after, to: after, visible: 0..<3)?.steps.isEmpty == true)
    }

    @Test func theRowAboveIsKeptWhenAllThatShowsGoesAway() throws {
        let rows = drawn(messages("abcdef"))
        let after = [rows[0], rows[1], rows[5]]
        let changes = try #require(ListChanges(from: rows, to: after, visible: 2..<5))
        let step = try #require(changes.steps.first)
        #expect(changes.steps.count == 1)
        #expect(step.kept == 1)
        #expect(!step.isAboveReader, "so the rows below come up into the hole")
        #expect(step.removed == [2, 3, 4])
    }

    @Test func theListIsMadeAnewWhenNothingIsLeftDownToTheReader() {
        let before = drawn(messages("abcd"))
        #expect(ListChanges(from: before, to: drawn(messages("cd")), visible: 0..<2) == nil)
        #expect(ListChanges(from: before, to: [], visible: 0..<4) == nil)
        #expect(ListChanges(from: [], to: before, visible: 0..<0) == nil)
    }

    @Test func aRowThatGrowsMovesOnlyWhatIsOnTheFarSideOfTheReader() {
        let rows = drawn(messages("abcdef"))
        let changes = ListChanges(fitting: [0, 2, 3, 5], in: rows, visible: 1..<4)
        #expect(changes.steps.map(\.redrawn) == [[0, 2], [3, 5]])
        #expect(changes.steps.map(\.isAboveReader) == [true, false])
        #expect(changes.steps.map(\.kept) == [3, 3])
        #expect(ListChanges(fitting: [], in: rows, visible: 1..<4).steps.isEmpty)
    }

    @Test func rowsWithTheSameIDAreToldApart() throws {
        let unknown = TimelineRow(id: .unknown, content: .marker)
        let before = drawn([unknown] + messages("a") + [unknown] + messages("b"))
        let after = drawn(messages("a") + [unknown] + messages("b") + [unknown, unknown])
        let changes = try #require(ListChanges(from: before, to: after, visible: 1..<2))
        #expect(list(before, after: changes.steps) == after.map(\.row.id))
    }

    /// Every way to get from one list of up to four rows to another, seen from every row.
    @Test func theStepsAlwaysEndAtTheNewRows() {
        let lists = arrangements(of: Array("abcd"))
        var wrong: [String] = []
        for before in lists {
            let rows = drawn(messages(before))
            for after in lists {
                let wanted = drawn(messages(after))
                for reader in rows.indices {
                    let seen = reader..<reader + 1
                    guard let changes = ListChanges(from: rows, to: wanted, visible: seen)
                    else { continue }
                    let isRight =
                        list(rows, after: changes.steps) == wanted.map(\.row.id)
                        && changes.steps.allSatisfy(keepsToOneSide)
                    if !isRight { wrong.append("\(before) to \(after) from \(reader)") }
                }
            }
        }
        // Once for all of them: thousands of expectations take so long that other tests time out.
        #expect(wrong.isEmpty)
    }

    private func keepsToOneSide(_ step: ListChanges.Step) -> Bool {
        (step.redrawn + step.inserted).allSatisfy { ($0 < step.kept) == step.isAboveReader }
    }

    /// Every choice of some of `letters` in every order.
    private func arrangements(of letters: [Character]) -> [String] {
        [""]
            + letters.flatMap { letter in
                arrangements(of: letters.filter { $0 != letter }).map { String(letter) + $0 }
            }
    }
}
