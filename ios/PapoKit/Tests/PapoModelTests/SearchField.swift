//! A search from the first channel of an account, for tests that write in it as the field does.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
struct SearchField {
    let proof: FfiProductionProof
    let account: OpenAccount
    let search: MessageSearch
    /// The channels of the server. The search is from the first one.
    let channels: [String]

    var found: FoundMessages { search.found }

    /// Types this after the filters that are there, and waits for what is offered.
    func type(_ words: String) async {
        search.write(SearchText(filters: search.text.filters, typing: words))
        await search.lookingUp?.value
    }

    func member(_ index: Int) -> String {
        account.people.members.first { $0.username == "member-0000\(index)" }?.id ?? ""
    }

    var offered: [String?] {
        switch search.offer {
        case .values(let choices, _), .which(_, let choices, _): choices.map(\.name)
        case .filters, nil: []
        }
    }

    func asked() async throws -> [FfiProofSearchRequest] {
        try await proof.takeSearchRequests(server: .primary)
    }

    /// Waits for the answer to what was written last.
    func answered(line: Int = #line) async throws {
        try await eventually(line: line) { found.asking == nil }
    }
}

/// It is 12:00 on 25 December 2026 in Greenwich.
@MainActor
func withSearch(
    members: UInt32 = 8, language: SearchLanguage = .english, pause: Duration = .zero,
    isDirect: Bool = false, timeZone: TimeZone = .gmt,
    body: @MainActor (SearchField) async throws -> Void
) async throws {
    try await withProof(members: members) { proof in
        let direct = try await proof.setDirectConversations(server: .primary, members: [1])
        let session = try await proof.login(server: .primary)
        try await session.online()
        let account = OpenAccount(session)
        let following = Task { await account.follow() }
        try await eventually {
            account.people.members.count >= members && !account.channels.channels.isEmpty
        }
        let channels = proof.channelIds(server: .primary)
        let search = MessageSearch(
            of: account, channelId: isDirect ? direct[0] : channels[0], language: language,
            timeZone: timeZone, pause: pause, now: { Date(timeIntervalSince1970: 1_798_200_000) })
        let searching = Task { try await search.follow() }
        try await eventually { search.offer != nil }
        try await body(
            SearchField(proof: proof, account: account, search: search, channels: channels))
        searching.cancel()
        try await searching.value
        following.cancel()
        await following.value
    }
}
