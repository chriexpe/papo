import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct SearchDatesTests {
    @Test(arguments: [
        (FfiSearchDate.day(day: "2025-11-21"), "2025-11-21T00:00:00Z"),
        (.month(year: 2025, month: 2), "2025-02-01T00:00:00Z"),
        (.year(year: 2025), "2025-01-01T00:00:00Z"),
    ])
    func aDateFilterBeginsWithItsFirstDay(date: FfiSearchDate, first: String) throws {
        #expect(date.firstDay == (try Date(first, strategy: .iso8601)))
    }

    @Test func aDateThatCannotBeReadHasNoFirstDay() {
        #expect(FfiSearchDate.day(day: "soon").firstDay == nil)
    }
}
