//! Why a voice message was not recorded, or ended before the person ended it.

import PapoFFI

public enum RecordingProblem: Equatable, Sendable {
    /// Nobody records during a call.
    case inCall
    /// A call began. What was recorded until then is kept.
    case callTookOver
    /// It is as large as a file can be, and kept.
    case reachedLimit(bytes: UInt64)
    case noMicrophone
    /// Something else has the microphone.
    case microphoneBusy
    /// The microphone went away, and what was recorded with it.
    case microphoneStopped
    /// This build cannot record.
    case unsupported
    /// It could not be written or stored.
    case lost
    case nothingRecorded
    /// The one before is still being written.
    case stillFinishing
}

extension RecordingProblem {
    init(_ failure: FfiRecordingFailure) {
        self =
            switch failure {
            case .microphoneUnavailable: .noMicrophone
            case .microphoneBusy: .microphoneBusy
            case .deviceFailed: .microphoneStopped
            case .unsupported: .unsupported
            case .lost, .unrecognized: .lost
            }
    }

    /// Why the SDK did not begin. Nil when the account signed out meanwhile, which nobody needs to be
    /// told here.
    init?(refusal: any Error) {
        switch refusal {
        case FfiRecordingError.Boundary, FfiRecordingError.Outgoing(reason: .Session),
            FfiRecordingError.Outgoing(reason: .Boundary):
            return nil
        case FfiRecordingError.InCall: self = .inCall
        case FfiRecordingError.AlreadyRecording: self = .stillFinishing
        case FfiRecordingError.Unavailable: self = .unsupported
        default: self = .lost
        }
    }
}
