import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@Suite struct SearchTextTests {
    private let lia = SettledFilter(keyword: .from, value: .person("lia"))

    @Test func aSettledFilterLeavesTheWordsAndTheCaretWhereTheyWere() {
        var text = SearchText(typing: "🦀 from:lia bread")
        text.settle(lia, typedAt: 3..<11)
        #expect(text == SearchText(filters: [lia], typing: "🦀 bread"))

        text = SearchText(typed: "🦀 from:lia bread", caret: 2)
        text.settle(lia, typedAt: 3..<11)
        #expect(text == SearchText(filters: [lia], typed: "🦀 bread", caret: 2))
    }

    @Test func whatIsTypedAfterAFilterAtTheEndIsTheNextWord() {
        var text = SearchText(typing: "bread from:lia")
        text.settle(lia, typedAt: 6..<14)
        #expect(text == SearchText(filters: [lia], typing: "bread "))
        #expect(text.raw == "from:lia bread " && text.typedStart == 9)
    }

    @Test func theQuotesOfTheKeyboardAreReadAsStraightOnes() {
        let text = SearchText(filters: [lia], typing: "in:“bread room” crust")
        #expect(text.raw == "from:lia in:\"bread room\" crust")
        // So a place in one is the same place in the other.
        #expect(text.raw.utf16.count == text.typedStart + text.typed.utf16.count)
    }

    @Test func aFilterTakesThePlaceOfOneItCannotStandBeside() {
        func filters(_ added: SettledFilter, to filters: [SettledFilter]) -> [SettledFilter] {
            var text = SearchText(filters: filters)
            text.settle(added, typedAt: 0..<0)
            return text.filters
        }
        let otto = SettledFilter(keyword: .from, value: .person("otto"))
        let aboutLia = SettledFilter(keyword: .mentions, value: .person("lia"))
        let before = SettledFilter(keyword: .before, value: .date(.year(year: 2026)))
        let after = SettledFilter(keyword: .after, value: .date(.month(year: 2025, month: 3)))
        let during = SettledFilter(keyword: .during, value: .date(.day(day: "2025-11-21")))
        #expect(filters(otto, to: [lia, aboutLia]) == [aboutLia, otto])
        #expect(filters(after, to: [before]) == [before, after])
        #expect(filters(during, to: [before, lia, after]) == [lia, during])
        #expect(filters(before, to: [during]) == [before])

        let link = SettledFilter(keyword: .has, value: .link)
        let file = SettledFilter(keyword: .has, value: .file)
        #expect(filters(file, to: [link]) == [link, file])
        #expect(filters(link, to: [link, file]) == [file, link])

        let text = SearchText(filters: [before, after, during, link, file])
        #expect(text.raw == "before:2026 after:2025-03 during:2025-11-21 has:link has:file ")
    }

    @Test func aFieldWithNothingButSpacesIsEmpty() {
        #expect(SearchText(typing: "  ").isEmpty)
        #expect(!SearchText(filters: [lia]).isEmpty)
    }

    @Test func theLanguageSaysHowDatesAreRead() throws {
        let now = Date(timeIntervalSince1970: 1_767_319_200)  // 2 January 2026, 02:00 in Greenwich
        let brazil = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        #expect(
            SearchLanguage(localization: "pt-BR").calendar(at: now, in: brazil)
                == FfiSearchCalendar(today: "2026-01-01", order: .dayFirst, words: .portuguese))
        #expect(
            SearchLanguage(localization: "en").calendar(at: now, in: .gmt)
                == FfiSearchCalendar(today: "2026-01-02", order: .monthFirst, words: .english))
        #expect(SearchLanguage(localization: nil) == .english)
    }
}
