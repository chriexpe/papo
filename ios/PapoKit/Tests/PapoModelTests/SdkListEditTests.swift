import Testing

@testable import PapoModel

@Suite struct SdkListEditTests {
    @Test func everyEditRefersToTheListTheOneBeforeItLeft() throws {
        var list = [30, 40]
        try list.apply([.pushFront(20), .pushFront(10), .set(2, 31), .insert(4, 50), .remove(0)])
        #expect(list == [20, 31, 40, 50])
    }

    @Test func aResetAndTheEditsAfterItAreOneBatch() throws {
        var list = [1]
        try list.apply([.reset([10, 11, 12]), .truncate(2), .pushBack(13), .append([14, 15])])
        #expect(list == [10, 11, 13, 14, 15])
    }

    @Test func removingFromBothEndsAndClearing() throws {
        var list = [1, 2, 3]
        try list.apply([.popFront, .popBack])
        #expect(list == [2])
        try list.apply([.clear])
        #expect(list.isEmpty)
    }

    @Test func aBatchThatDoesNotFitChangesNothing() {
        var list = [1]
        #expect(throws: SdkListError.indexOutOfBounds) {
            try list.apply([.pushBack(2), .remove(.max)])
        }
        #expect(list == [1])
    }

    @Test(arguments: [
        SdkListEdit<Int>.popFront, .popBack, .set(0, 1), .remove(0), .insert(1, 1), .truncate(1),
    ])
    func anEmptyListRefusesWhatNeedsAnItem(edit: SdkListEdit<Int>) {
        var list: [Int] = []
        #expect(throws: SdkListError.indexOutOfBounds) { try list.apply([edit]) }
    }

    @Test func theEndIsAPlaceToInsertAndTheFullLengthOneToTruncateTo() throws {
        var list = [1, 2]
        try list.apply([.insert(2, 3), .truncate(3)])
        #expect(list == [1, 2, 3])
    }
}
