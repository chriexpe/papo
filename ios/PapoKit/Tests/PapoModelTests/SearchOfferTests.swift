import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct SearchOfferTests {
    @Test(.timeLimit(.minutes(1)))
    func anEmptyFieldOffersTheFiltersThatWorkHere() async throws {
        try await withSearch { field in
            #expect(
                field.search.offer
                    == .filters([.from, .in, .has, .mentions, .before, .after, .during]))
            await field.type("bread")
            #expect(field.search.offer == nil)
        }
        try await withSearch(isDirect: true) { field in
            #expect(field.search.offer == .filters([.from, .has, .before, .after, .during]))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilterOffersWhomItCanMeanAndTheChosenOneIsSettled() async throws {
        try await withSearch { field in
            try await field.proof.setMemberProfile(
                server: .primary, member: 2, profile: FfiProofProfile(nickname: "Lia Moreau"))
            try await field.proof.setPresence(
                server: .primary, member: 2, presence: .available, statusMessage: nil)
            try await eventually { field.account.people.name(of: field.member(2)) == "Lia Moreau" }

            field.search.begin(.from)
            #expect(field.search.text == SearchText(typing: "from:"))
            // The last offer stays until the next one is there.
            #expect(field.search.offer != nil)
            await field.search.lookingUp?.value
            #expect(field.offered.count >= 8)
            await field.type("bread from:li")
            guard case .values(let choices, .from) = field.search.offer else {
                Issue.record("nobody is offered")
                return
            }
            #expect(choices.map(\.name) == ["Lia Moreau"] && choices[0].username == "member-00002")
            #expect(try await field.asked() == [])

            field.search.choose(choices[0])
            let lia = SettledFilter(keyword: .from, value: .person(field.member(2)))
            #expect(field.search.text == SearchText(filters: [lia], typing: "bread "))
            #expect(field.search.offer == nil)
            try await field.answered()
            let asked = try await field.asked()
            #expect(asked.map(\.author) == [field.member(2)] && asked.map(\.text) == ["bread"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSearchWithAFilterTakesMoreOfThemAfterItsWords() async throws {
        try await withSearch { field in
            #expect(field.search.moreFilters.isEmpty, "the field offers all of them")
            await field.type("from:@member-00001 bread")
            #expect(field.search.moreFilters == [.in, .has, .mentions, .before, .after, .during])

            field.search.begin(.before)
            #expect(field.search.text.typed == "bread before:" && field.search.beginnings == 1)
            await field.search.lookingUp?.value
            #expect(field.search.moreFilters.isEmpty, "days are offered now")
            await field.type("bread before:2026-11-21 ")
            #expect(field.search.moreFilters == [.in, .has, .mentions, .after])

            await field.type("bread in:nowhere")
            #expect(field.search.moreFilters == [.has, .mentions, .after], "one of a kind")
            await field.type("\"bread")
            #expect(field.search.moreFilters.isEmpty, "it would be a part of the quote")
            await field.type("bread")
            field.search.isComposing = true
            #expect(field.search.moreFilters.isEmpty, "a word would be lost")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aDayFromTheCalendarIsTheOneOfThePersonsTimeZone() async throws {
        // It is the 26th there already.
        let auckland = try #require(TimeZone(identifier: "Pacific/Auckland"))
        try await withSearch(timeZone: auckland) { field in
            field.search.askForDay()
            #expect(field.search.dayQuestion == nil, "no filter needs one")
            await field.type("bread before:")
            field.search.askForDay()
            #expect(field.search.dayQuestion?.keyword == .before)
            // The panel takes the caret from the field.
            field.search.write(SearchText(typed: "bread before:", caret: nil))

            field.search.choose(day: Date(timeIntervalSince1970: 1_798_200_000))
            #expect(field.search.dayQuestion == nil && field.search.text.typed == "bread ")
            #expect(
                field.search.text.filters == [
                    SettledFilter(keyword: .before, value: .date(.day(day: "2026-12-26")))
                ])
            try await field.answered()
            #expect(try await field.asked().last?.dateEnd == "2026-12-25")

            await field.type("after:")
            field.search.askForDay()
            field.search.leaveDay()
            field.search.choose(day: Date(timeIntervalSince1970: 1_798_200_000))
            #expect(field.search.text.typed == "after:", "nobody asks any more")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPersonIsNotTakenForAChannelWhileTheNextOfferIsLookedUp() async throws {
        try await withSearch { field in
            await field.type("from:member")
            guard case .values(let people, .from) = field.search.offer else {
                Issue.record("nobody is offered")
                return
            }
            field.search.write(SearchText(typing: "in:boundary"))
            // They are still on the screen.
            field.search.choose(people[0])
            #expect(field.search.text == SearchText(typing: "in:boundary"))
            await field.search.lookingUp?.value
            guard case .values(_, .in) = field.search.offer else {
                Issue.record("no channel is offered")
                return
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFinishedFilterIsSettledByTheSpaceAfterIt() async throws {
        try await withSearch(language: .portuguese) { field in
            await field.type("de:@member-00001")
            #expect(field.search.text.filters.isEmpty)
            await field.type("de:@member-00001 em:#boundary-channel-0001 antes:21/11 pão")
            #expect(field.search.text.typed == "pão")
            #expect(
                field.search.text.filters == [
                    SettledFilter(keyword: .from, value: .person(field.member(1))),
                    SettledFilter(keyword: .in, value: .channel(field.channels[1])),
                    SettledFilter(keyword: .before, value: .date(.day(day: "2026-11-21"))),
                ])
            try await field.answered()
            let asked = try #require(try await field.asked().last)
            #expect(asked.author == field.member(1) && asked.channelId == field.channels[1])
            #expect(asked.dateEnd == "2026-11-20" && asked.dateStart == nil)
            #expect(asked.text == "pão")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func nothingIsSearchedForUntilAnAmbiguousNameIsChosen() async throws {
        try await withSearch { field in
            await field.type("from:member bread")
            guard case .which(name: "member", let choices, of: .from) = field.search.offer else {
                Issue.record("it isn't asked who is meant")
                return
            }
            // Nobody is taken for the person: they would not see who.
            field.search.submit()
            await field.search.lookingUp?.value
            #expect(field.search.text.filters.isEmpty && field.search.offer != nil)
            #expect(field.found.content == .nothing)
            field.search.choose(try #require(choices.last))
            try await field.answered()
            #expect(field.search.text.typed == "bread" && field.search.text.filters.count == 1)
            #expect(try await field.asked().count == 1)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theSearchKeyTakesWhatTheFilterSaysOrElseTheFirstOffer() async throws {
        try await withSearch { field in
            await field.type("mentions:member-0000")
            #expect(field.offered.first == "member-00000")
            field.search.submit()
            #expect(
                field.search.text.filters
                    == [SettledFilter(keyword: .mentions, value: .person(field.member(0)))])

            await field.type("during:yest")
            #expect(field.offered == ["yesterday"])
            await field.type("during:2025")
            field.search.submit()
            #expect(
                field.search.text.filters.last
                    == SettledFilter(keyword: .during, value: .date(.year(year: 2025))))
            #expect(field.search.text.typed.isEmpty)

            // Before it is known who is meant.
            field.search.write(
                SearchText(filters: field.search.text.filters, typing: "from:@member-0000"))
            field.search.submit()
            #expect(field.search.text.filters.count == 2)
            await field.search.lookingUp?.value
            #expect(
                field.search.text.filters.last
                    == SettledFilter(keyword: .from, value: .person(field.member(0))))
            try await field.answered()
            let asked = try #require(try await field.asked().last)
            #expect(asked.dateStart == "2025-01-01" && asked.dateEnd == "2025-12-31")
            #expect(asked.mention == field.member(0))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aLinkAndAFileCanBeAskedForTogether() async throws {
        try await withSearch(language: .portuguese) { field in
            field.search.begin(.has)
            #expect(field.search.text == SearchText(typing: "tem:"))
            await field.search.lookingUp?.value
            guard case .values(let kinds, .has) = field.search.offer else {
                Issue.record("nothing is offered")
                return
            }
            #expect(kinds.map(\.value) == [.link, .file])
            field.search.choose(kinds[0])
            #expect(field.search.text.filters == [SettledFilter(keyword: .has, value: .link)])

            await field.type("tem:arq")
            field.search.submit()
            await field.type("tem:link pão")
            let both = [
                SettledFilter(keyword: .has, value: .file),
                SettledFilter(keyword: .has, value: .link),
            ]
            #expect(field.search.text == SearchText(filters: both, typing: "pão"))
            try await field.answered()
            let asked = try #require(try await field.asked().last)
            #expect(asked.has == "link" && asked.containsAttachment == true)
            #expect(asked.text == "pão")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChannelIsLookedForOnTheWholeServer() async throws {
        try await withSearch { field in
            field.search.look(in: .conversation)
            await field.type("in:#boundary-channel-0002 bread")
            #expect(field.search.scope == .server)
            field.search.look(in: .conversation)
            #expect(field.search.text == SearchText(typing: "bread"))
            try await field.answered()
            #expect(try await field.asked().map(\.channelId).last == field.channels[0])
        }
    }
}
