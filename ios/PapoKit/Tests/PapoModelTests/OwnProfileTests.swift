import Foundation
import PapoFFI
import Testing

@testable import PapoModel

// One after another: each holds a server and a client, and a process may open only so many files.
@MainActor
@Suite(.serialized) struct OwnProfileTests {
    /// Opens the account and its own profile, as the app does, while `body` runs. Unless
    /// `everybodyHears` of what the account changes, nobody does, itself included.
    private func withOwnProfile(
        everybodyHears: Bool = true,
        body: @MainActor (FfiProductionProof, OpenAccount, PersonProfile) async throws -> Void
    ) async throws {
        try await withProofServer { proof, session in
            if everybodyHears { try await proof.announceProfiles(server: .primary) }
            let account = OpenAccount(session)
            let following = Task { await account.follow() }
            let userId = account.id.userId
            let profile = PersonProfile(session: session, userId: userId)
            let staying = Task { await profile.stay() }
            try await eventually {
                profile.facts != nil && account.facts.roster[userId]?.presence == .available
            }
            try await body(proof, account, profile)
            staying.cancel()
            await staying.value
            following.cancel()
            await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aTextIsChangedAndShowsEvenWhenNobodyIsTold() async throws {
        try await withOwnProfile(everybodyHears: false) { _, account, profile in
            _ = try await account.session.operations().updateProfile(
                request: FfiUpdateUserRequest(
                    nickname: "", status: "", description: "", typing: nil))
            try await account.ownProfile.carryOut(.text(.displayName, "Lia"))
            try await account.ownProfile.carryOut(.text(.about, "Bakes"))
            try await eventually { profile.facts?.about == "Bakes" }
            #expect(profile.facts?.member.nickname == "Lia")
            try await eventually { account.people[account.id.userId]?.nickname == "Lia" }

            // Taken away again, and the other one stays.
            try await account.ownProfile.carryOut(.text(.about, ""))
            try await eventually { profile.facts?.about == nil }
            #expect(ProfileText.displayName.words(in: profile.facts) == "Lia")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func everyTextShowsOnTheProfileAndEverybodyHearsOfIt() async throws {
        try await withOwnProfile { _, account, profile in
            for (text, words) in zip(
                ProfileText.allCases, ["Lia", "Back at four", "Bakes", "kneads"])
            {
                try await account.ownProfile.carryOut(.text(text, words))
                try await eventually { text.words(in: profile.facts) == words }
            }
            let userId = account.id.userId
            try await eventually { account.facts.roster[userId]?.status == "Back at four" }
            #expect(ProfileText.displayName.words(in: profile.facts) == "Lia")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChangeIsOnItsWayUntilTheServerTookIt() async throws {
        try await withOwnProfile { proof, account, profile in
            let own = account.ownProfile
            let hold = try await proof.holdProfileChange(server: .primary, part: .words)
            let changing = Task { try await own.carryOut(.text(.displayName, "Lia")) }
            try await hold.started()
            #expect(own.isChanging(.text(.displayName)) && !own.isChanging(.text(.about)))
            #expect(profile.facts?.member.nickname == nil)
            hold.release()
            try await changing.value
            #expect(!own.isChanging(.text(.displayName)))
            try await eventually { profile.facts?.member.nickname == "Lia" }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aRefusedChangeLeavesWhatWasThere() async throws {
        try await withOwnProfile { proof, account, profile in
            let own = account.ownProfile
            try await own.carryOut(.text(.displayName, "Lia"))
            try await proof.failNextProfileChange(server: .primary, part: .words, status: 500)
            let change = ProfileChange.text(.displayName, "Lea")
            await #expect(throws: FfiOperationError.self) { try await own.carryOut(change) }
            #expect(!own.isChanging(change.part) && !change.isSettled(own, profile.facts))
            #expect(profile.facts?.member.nickname == "Lia")

            try await proof.failNextProfileChange(server: .primary, part: .presence, status: 403)
            let away = ProfileChange.presence(.away)
            await #expect(throws: FfiOperationError.self) { try await own.carryOut(away) }
            #expect(own.presence == .available && !away.isSettled(own, profile.facts))

            // Nothing was sent again by itself, and the same goes through when it is asked for.
            try await own.carryOut(change)
            try await eventually { change.isSettled(own, profile.facts) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChosenPresenceHoldsUntilSomethingElseIsHeard() async throws {
        try await withOwnProfile(everybodyHears: false) { proof, account, _ in
            let own = account.ownProfile
            let userId = account.id.userId
            #expect(own.presence == .available)
            // Nobody hears of this one, the account neither.
            try await own.carryOut(.presence(.busy))
            #expect(own.presence == .busy)
            // The list of people changes, and the account in it does not.
            try await proof.setPresence(
                server: .primary, member: 1, presence: .away, statusMessage: nil)
            try await eventually { account.facts.roster.onlineCount == 2 }
            #expect(account.facts.roster[userId]?.presence == .available && own.presence == .busy)

            try await proof.announceProfiles(server: .primary)
            try await own.carryOut(.presence(.away))
            #expect(own.presence == .away)
            try await eventually { account.facts.roster[userId]?.presence == .away }
            try await own.carryOut(.presence(.available))
            try await eventually { account.facts.roster[userId]?.presence == .available }
            #expect(own.presence == .available)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPresenceChosenElsewhereIsHeard() async throws {
        try await withOwnProfile { proof, account, _ in
            _ = try await account.session.operations().updateStatus(
                request: FfiUpdateStatusRequest(status: "busy"))
            try await eventually { account.ownProfile.presence == .busy }
            // Without a connection nothing is heard, which is no choice.
            try await proof.setGatewayAvailable(server: .primary, available: false)
            try await proof.disconnectGateway(server: .primary)
            let userId = account.id.userId
            try await eventually { account.facts.roster[userId]?.presence == nil }
            #expect(account.ownProfile.presence == .busy)
        }
    }

    /// The whole way of a photo: chosen, turned and cut, sent, announced and read again.
    @Test(.timeLimit(.minutes(1)))
    func aPhotoIsTheTurnedPartThatWasChosen() async throws {
        try await withOwnProfile { _, account, _ in
            let source = FfiMediaSource.userAvatar(user: account.id.userId)
            // Only the upper left quarter has something in it, which takes many bytes.
            let file = Data.png(width: 400, height: 200) { x, y in
                x < 200 && y < 100 ? .noise(x, y) : .grey
            }
            let picture = try await account.session.choose(PickedFile(name: "a.png", bytes: file))
            #expect(picture.width == 400 && picture.height == 200)

            var crop = PictureCrop(width: picture.width, height: picture.height, form: .fixed(1))
            crop.zoom(to: 2)
            crop.move(by: CGSize(width: 900, height: 900), inFrameOfWidth: 100)
            crop.turn()
            var revision = account.pictureChanges.revision(of: source)
            try await account.ownProfile.carryOut(.photo(picture, crop))
            try await eventually { account.pictureChanges.revision(of: source) > revision }
            let busy = try await account.session.pictureData(source)

            // The same place on the other side of the picture.
            crop.move(by: CGSize(width: 0, height: -900), inFrameOfWidth: 100)
            revision = account.pictureChanges.revision(of: source)
            try await account.ownProfile.carryOut(.photo(picture, crop))
            try await eventually { account.pictureChanges.revision(of: source) > revision }
            let plain = try await account.session.pictureData(source)
            #expect(busy.count > 10 * plain.count)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aBannerShowsAndIsTakenAwayAgain() async throws {
        try await withOwnProfile { _, account, profile in
            let own = account.ownProfile
            // Larger than any other request that the server takes, as a photograph is.
            let file = Data.png(width: 600, height: 300) { x, y in .noise(x, y) }
            let picture = try await account.session.choose(PickedFile(name: "a.png", bytes: file))
            let crop = PictureCrop(width: picture.width, height: picture.height, form: .fixed(3))
            try await own.carryOut(.banner(picture, crop))
            try await eventually { profile.facts?.bannerMedia != nil }
            let banner = try #require(profile.facts?.bannerMedia)
            let sent = try await account.session.pictureData(.blob(mediaId: banner))
            #expect(sent.count > 128 * 1024)

            #expect(!ProfileChange.noBanner.isSettled(own, profile.facts))
            try await own.carryOut(.noBanner)
            try await eventually { ProfileChange.noBanner.isSettled(own, profile.facts) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileThatIsNoPictureIsNotChosen() async throws {
        try await withProofServer { _, session in
            func problem(_ bytes: Data) async -> ChosenPictureProblem? {
                do {
                    _ = try await session.choose(PickedFile(name: "a", bytes: bytes))
                    return nil
                } catch {
                    return error
                }
            }
            #expect(await problem(Data("a letter".utf8)) == .unreadable)
            #expect(await problem(Data([UInt8](Data.png)[..<40])) == .unreadable)
            // The first bytes of what the iPhone's camera writes.
            let camera = Data([0, 0, 0, 24] + "ftypheic".utf8 + [0, 0, 0, 0] + "mif1heic".utf8)
            #expect(await problem(camera) == .foreignFormat)
            #expect(await problem(.png) == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func afterSigningOutNothingIsChangedAnyMore() async throws {
        try await withOwnProfile { _, account, _ in
            try await account.session.auth().logout()
            await #expect(throws: (any Error).self) {
                try await account.ownProfile.carryOut(.text(.displayName, "Lia"))
            }
            #expect(!account.ownProfile.isChanging(.text(.displayName)))
        }
    }
}
