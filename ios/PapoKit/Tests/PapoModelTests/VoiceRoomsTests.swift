//! Who is in the voice channels and in the call, against the loopback server.

import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct VoiceRoomsTests {
    @Test(.timeLimit(.minutes(1)))
    func whoSitsInAVoiceChannelIsKnownWithoutJoining() async throws {
        try await withRooms { rooms, channelId, proof, _ in
            #expect(rooms[channelId] == nil)
            try await proof.seat(2, isMuted: true)
            try await proof.seat(3)
            try await eventually { rooms[channelId]?.people.count == 2 }
            let people = try #require(rooms[channelId]?.people)
            #expect(people.filter { $0.audio == .micOff }.count == 1)
            #expect(people.allSatisfy { $0.name != nil && !$0.isYou && !$0.isTalking })
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whoTalksComesFirstInTheListAndStaysWhereTheyAreOtherwise() async throws {
        try await withRooms { rooms, channelId, proof, _ in
            try await proof.seat(2)
            try await proof.seat(3)
            try await eventually { rooms[channelId]?.people.count == 2 }
            let room = try #require(rooms[channelId])
            let order = room.people.map(\.userId)
            let last = try #require(room.listed.last)
            let number: UInt32 = last.name?.hasSuffix("2") == true ? 2 : 3
            try await proof.talkInVoice(server: .primary, members: [number])
            try await eventually { room.recent.map(\.userId) == [last.userId] }
            #expect(room.listed.first?.userId == last.userId)
            #expect(room.people.map(\.userId) == order)

            // The ring ends by itself a moment after the last word.
            try await proof.talkInVoice(server: .primary, members: [])
            try await eventually { room.people.allSatisfy { !$0.isTalking } }
            #expect(room.recent.map(\.userId) == [last.userId])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aVoiceChannelMayBeJoinedAndATextChannelNot() async throws {
        try await withRooms { rooms, channelId, proof, _ in
            try await eventually { rooms.access(to: channelId) == .allowed }
            let text = proof.channelIds(server: .primary)[0]
            #expect(rooms.access(to: text) == .unknown)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aChannelThatEverybodyLeftIsEmpty() async throws {
        try await withRooms { rooms, channelId, _, session in
            #expect(rooms[channelId] == nil)
            var settings = defaultCallSettings()
            settings.audio = .micOff
            let call = try session.joinCall(channelId: channelId, settings: settings)
            try await eventually { rooms[channelId]?.people.first?.isYou == true }
            call.leave()
            try await eventually { rooms[channelId] == nil }
        }
    }
}

extension FfiProductionProof {
    func seat(
        _ member: UInt32, isMuted: Bool = false, showsCamera: Bool = false,
        sharesScreen: Bool = false
    ) async throws {
        try await seatInVoice(
            server: .primary, member: member, isMuted: isMuted, showsCamera: showsCamera,
            sharesScreen: sharesScreen)
    }
}

@MainActor
private func withRooms(
    _ body:
        @MainActor (VoiceRooms, String, FfiProductionProof, FfiSession) async throws -> Void
) async throws {
    try await withProofServer { proof, session in
        let rooms = VoiceRooms()
        let following = Task { try await rooms.follow(session) }
        try await body(rooms, proof.voiceChannel(server: .primary), proof, session)
        following.cancel()
        try await following.value
    }
}
