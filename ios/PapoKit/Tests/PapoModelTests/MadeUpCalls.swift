//! A call for tests: the loopback server's voice channel, media that the SDK's proof makes up, and an
//! iPhone that only counts what is asked of it.

import PapoFFI

@testable import PapoModel

/// An iPhone that keeps count of what a call asks of it.
@MainActor
final class CountingDevice: CallDevice {
    var letsUseMicrophone = true
    var letsUseCamera = true
    private(set) var hasSound = false
    private(set) var asked = 0
    var whileTakingSound: () -> Void = {}

    func mayUseMicrophone() async -> Bool {
        asked += 1
        return letsUseMicrophone
    }

    func mayUseCamera() async -> Bool { letsUseCamera }

    func takeSound() async {
        hasSound = true
        whileTakingSound()
    }

    func giveSoundBack() { hasSound = false }
}

extension FfiCallSettings {
    static var speaking: FfiCallSettings {
        var settings = defaultCallSettings()
        settings.audio = .live
        return settings
    }
}

extension RunningCall {
    var data: FfiActiveCallData? {
        if case .running(let data) = standing { data } else { nil }
    }
}

@MainActor
func withCall(
    _ body:
        @MainActor (RunningCall, CountingDevice, CallPlace, FfiProductionProof) async throws -> Void
) async throws {
    try await withProofServer { proof, session in
        let device = CountingDevice()
        let call = RunningCall(client: try proof.client(), device: device)
        let following = Task { try await call.follow() }
        let place = CallPlace(
            account: session.account(), channelId: proof.voiceChannel(server: .primary))
        try await eventually {
            try session.connectVoice(channelId: place.channelId) == .allowed
        }
        try await body(call, device, place, proof)
        call.leave()
        following.cancel()
        try await following.value
    }
}
