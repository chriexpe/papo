//! What the person set for somebody counts in every call with them, also after the app started again.

import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct CallVolumesTests {
    private let name = "CallVolumesTests." + UUID().uuidString

    @Test(.timeLimit(.minutes(1)))
    func whoIsQuieterStaysSoAndTheOthersAreLeftAlone() async throws {
        try await withVolumes { volumes, call, place, proof in
            volumes["somebody else"] = PersonVolume(percent: 10)
            try await proof.seat(2)
            try await proof.seat(3)
            await call.join(place, with: .speaking)
            try await eventually { call.data?.participants.count == 3 }
            let quiet = try #require(call.people.people.first { !$0.isYou }).userId

            volumes[quiet] = PersonVolume(percent: 40)
            try await eventually { call.playback(of: quiet)?.gainPercent == 40 }
            volumes[quiet].isMuted = true
            try await eventually { call.playback(of: quiet)?.muted == true }
            #expect(call.playback(of: quiet)?.gainPercent == 40)
            for person in call.data?.participants ?? [] where person.userId != quiet {
                #expect(person.microphonePlayback == .asAtFirst)
            }

            volumes[quiet] = PersonVolume()
            try await eventually { call.playback(of: quiet) == .asAtFirst }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theNextCallHasTheSameVolumes() async throws {
        try await withVolumes { volumes, call, place, proof in
            try await proof.seat(2)
            await call.join(place, with: .speaking)
            try await eventually { call.data?.participants.count == 2 }
            let person = try #require(call.people.people.first { !$0.isYou }).userId
            volumes[person] = PersonVolume(percent: 160, isMuted: true)
            call.leave()

            let first = call.data?.attempt
            await call.join(place, with: .speaking)
            try await eventually {
                call.data?.attempt != first
                    && call.playback(of: person)
                        == FfiPlaybackSettings(gainPercent: 160, muted: true)
            }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aVolumeOutlivesTheAppAndNeverGoesPastItsEnds() async throws {
        try await withProof { proof in
            let client = try proof.client()
            let store = try #require(UserDefaults(suiteName: name))
            defer { store.removePersistentDomain(forName: name) }
            let volumes = CallVolumes(client: client, store: store)
            volumes["quiet"] = PersonVolume(percent: 30, isMuted: true)
            volumes["loud"] = PersonVolume(percent: 900)
            volumes["silent"] = PersonVolume(percent: -5)
            volumes["changed back"] = PersonVolume(percent: 30)
            volumes["changed back"] = PersonVolume()

            let later = CallVolumes(client: client, store: store)
            #expect(later["quiet"] == PersonVolume(percent: 30, isMuted: true))
            #expect(later["loud"].percent == 200)
            #expect(later["silent"].percent == 0)
            #expect(later["changed back"] == PersonVolume())
            #expect(store.dictionary(forKey: "calls.volumes")?.count == 3)
        }
    }

    private func withVolumes(
        _ body:
            @MainActor (
                CallVolumes, RunningCall, CallPlace, FfiProductionProof
            ) async throws -> Void
    ) async throws {
        try await withCall { call, _, place, proof in
            let store = try #require(UserDefaults(suiteName: name))
            defer { store.removePersistentDomain(forName: name) }
            let volumes = CallVolumes(client: try proof.client(), store: store)
            let following = Task { try await volumes.follow() }
            try await body(volumes, call, place, proof)
            following.cancel()
            try await following.value
        }
    }
}

extension FfiPlaybackSettings {
    fileprivate static var asAtFirst: FfiPlaybackSettings {
        FfiPlaybackSettings(gainPercent: 100, muted: false)
    }
}

extension RunningCall {
    fileprivate func playback(of userId: String) -> FfiPlaybackSettings? {
        data?.participants.first { $0.userId == userId }?.microphonePlayback
    }
}
