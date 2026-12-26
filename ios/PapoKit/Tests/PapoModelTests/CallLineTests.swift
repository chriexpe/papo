//! What a call says of itself, and what it warns of, against the loopback server.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CallLineTests {
    @Test(.timeLimit(.minutes(1)))
    func aChannelSaysWhoTalksAndHowManyThereAre() async throws {
        try await withProofServer { proof, session in
            let rooms = VoiceRooms()
            let following = Task { try await rooms.follow(session) }
            let channelId = proof.voiceChannel(server: .primary)
            try await proof.seat(2)
            try await eventually { rooms[channelId]?.line == .alone }
            try await proof.seat(3)
            try await eventually { rooms[channelId]?.line == .here(2) }
            try await proof.talkInVoice(server: .primary, members: [3])
            try await eventually {
                guard case .talking(let person, among: 2) = rooms[channelId]?.line else {
                    return false
                }
                return person.name?.hasSuffix("3") == true
            }
            // They are shown for a while longer, and are not said to talk.
            try await proof.talkInVoice(server: .primary, members: [])
            try await eventually { rooms[channelId]?.line == .here(2) }
            #expect(rooms[channelId]?.recent.count == 1)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoTalksInTheCallIsShownFirst() async throws {
        try await withCall { call, _, place, proof in
            try await proof.seat(2)
            try await proof.seat(3)
            await call.join(place, with: .speaking)
            try await eventually { call.people.people.count == 3 }
            #expect(call.people.people.last?.isYou == true)
            try await proof.talkInVoice(server: .primary, members: [3])
            try await eventually { call.people.recent.first?.name?.hasSuffix("3") == true }
            #expect(call.people.recent.first?.isTalking == true)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatIsWrongWithACallComesBeforeWhoIsInIt() async throws {
        try await withCall { call, device, place, proof in
            #expect(call.line == nil && call.place == nil)
            device.whileTakingSound = {
                #expect(call.line == .trouble(.connecting))
                #expect(call.place == place)
            }
            await call.join(place, with: .speaking)
            try await eventually { call.data != nil }
            #expect(call.line == .trouble(.connecting))
            #expect(call.place == place)
            call.leave()
            try await eventually { call.after(place) != nil }
            #expect(call.line == nil && call.place == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theCallKnowsItsPeopleAndOtherChannelsAreAsTheServerTells() async throws {
        try await withCall { call, _, place, proof in
            let rooms = VoiceRooms()
            #expect(call.people(in: place, of: rooms) == nil)
            await call.join(place, with: .speaking)
            try await eventually { !call.people.people.isEmpty }
            #expect(call.people(in: place, of: rooms) === call.people)
            let text = CallPlace(
                account: place.account, channelId: proof.channelIds(server: .primary)[0])
            #expect(call.people(in: text, of: rooms) == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aShortListSaysHowManyMoreThereAre() async throws {
        try await withProofServer { proof, session in
            let rooms = VoiceRooms()
            let following = Task { try await rooms.follow(session) }
            let channelId = proof.voiceChannel(server: .primary)
            for member: UInt32 in 2...7 { try await proof.seat(member) }
            try await eventually { rooms[channelId]?.people.count == 6 }
            let room = try #require(rooms[channelId])
            #expect(room.first(5).shown == Array(room.people.prefix(5)))
            #expect(room.first(5).more == 1)
            #expect(room.first(6).more == 0)
            following.cancel()
            try await following.value
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aWarningIsNewsOnceUntilItComesBack() async throws {
        try await withCall { call, _, place, _ in
            await call.join(place, with: .speaking)
            try await eventually { call.data != nil }
            var data = try #require(call.data)
            var warnings = CallWarnings()
            data.warnings = [.codecFallback, .microphoneUnavailable]
            #expect(warnings.notices(newIn: data) == [.noMicrophone])
            data.warnings = [.microphoneUnavailable, .audioProcessingUnavailable]
            #expect(warnings.notices(newIn: data) == [.noProcessing])
            data.warnings = []
            #expect(warnings.notices(newIn: data) == [])
            data.warnings = [.microphoneUnavailable]
            #expect(warnings.notices(newIn: data) == [.noMicrophone])
            // Another call has its own.
            data.attempt += 1
            #expect(warnings.notices(newIn: data) == [.noMicrophone])
        }
    }
}
