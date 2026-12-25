import PapoFFI
import Testing

@testable import PapoModel

@Suite struct ProfileTextTests {
    private let profile = FfiProfileItem(
        member: FfiMemberItem(
            id: "1", username: "lia", nickname: "Lia", roles: [], banned: nil, nameColour: nil),
        description: "Bakes.", typingPhrase: "kneads", statusMessage: " ", memberSince: nil,
        bannerMedia: nil)

    @Test func eachTextSaysWhatTheProfileHoldsOfIt() {
        let words = ProfileText.allCases.map { $0.words(in: profile) }
        #expect(words == ["Lia", nil, "Bakes.", "kneads"])
        #expect(ProfileText.about.words(in: nil) == nil)
    }

    @Test func aTextIsChangedAlone() {
        func change(
            _ nickname: String? = nil, _ status: String? = nil, _ about: String? = nil,
            _ typing: String? = nil
        ) -> FfiProfileChange {
            FfiProfileChange(
                nickname: nickname, statusMessage: status, description: about, typing: typing)
        }
        #expect(ProfileText.displayName.change(to: "Li") == change("Li"))
        #expect(ProfileText.statusMessage.change(to: "") == change(nil, ""))
        #expect(ProfileText.about.change(to: "Li") == change(nil, nil, "Li"))
        #expect(ProfileText.typingPhrase.change(to: "Li") == change(nil, nil, nil, "Li"))
    }

    @Test func aTextIsCutAsServersCountAndSavedWithoutTheBlanksAroundIt() {
        // One letter to a person, two for a server.
        var entry = ProfileTextEntry(.displayName, words: String(repeating: "e\u{301}", count: 17))
        #expect(entry.count == 34)
        entry.keepToLimit()
        #expect(entry.count == 32 && entry.words.count == 16)
        entry.typed = " Lia\n"
        #expect(entry.words == "Lia" && entry.count == 5)
        #expect(ProfileTextEntry(.about, words: nil).words.isEmpty)
    }
}
