//! What a call says about the sound, the camera and the screen of this iPhone while it goes on. What is wrong with its
//! connection is `RunningCall.trouble`.

public import PapoFFI

public enum CallNotice: CaseIterable, Sendable {
    /// Nothing to speak into. The person only listens.
    case noMicrophone
    /// The others may hear noise, and themselves.
    case noProcessing
    /// The microphone sends all the time, and not only what is said.
    case noSpeechDetection
    case noCamera
    /// Another app has it.
    case cameraIsBusy
    /// The own screen does not get to the others.
    case screenIsNotShared

    fileprivate init?(_ warning: FfiCallWarning) {
        switch warning {
        case .microphoneUnavailable: self = .noMicrophone
        case .audioProcessingUnavailable: self = .noProcessing
        case .speechDetectionUnavailable: self = .noSpeechDetection
        case .cameraUnavailable: self = .noCamera
        case .cameraBusy: self = .cameraIsBusy
        case .screenShareFailed: self = .screenIsNotShared
        default: return nil
        }
    }
}

/// Finds what is new in what a call warns of. The SDK repeats a warning for as long as it holds.
struct CallWarnings {
    private var last: (account: FfiAccountId, attempt: UInt64, notices: [CallNotice])?

    /// Each one once, and again when it had gone away. Every call starts afresh.
    mutating func notices(newIn call: FfiActiveCallData) -> [CallNotice] {
        let now = call.warnings.compactMap(CallNotice.init)
        let isSameCall = last.map { $0.account == call.account && $0.attempt == call.attempt }
        let before = isSameCall == true ? last?.notices ?? [] : []
        last = (call.account, call.attempt, now)
        return now.filter { !before.contains($0) }
    }
}

extension CallNotice {
    /// Follows the calls of the client and hands on what is new, until it closes or the task is
    /// cancelled.
    @MainActor
    public static func follow(
        _ client: FfiClient, _ tell: @escaping @MainActor (CallNotice) -> Void
    ) async throws {
        var warnings = CallWarnings()
        try await PapoModel.follow(client.subscribeClientCall()) { view in
            guard case .active(let call) = view else { return }
            warnings.notices(newIn: call.data()).forEach(tell)
        }
    }
}
