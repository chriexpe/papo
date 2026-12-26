//! Recording a voice message in a conversation: what the press on the microphone starts, and what is
//! said about it, under the field or, once the person has left, at the top of the app.

import PapoFFI
import PapoModel
import SwiftUI

extension AppModel {
    /// The microphone beside an empty field was pressed. `place` is what the conversation is called.
    func record(in composer: Composer, called place: String) {
        let recording = voice.start(in: composer, with: FfiRecorderSettings(callSettings))
        Task {
            switch await recording.value {
            case .settled:
                break
            case .refused:
                outcomes.reportRefusal(String(localized: "Papo can’t use the microphone."))
            case .keptAway:
                tell { $0.confirm(String(localized: "Your recording was kept in \(place).")) }
            case .lostAway(let problem):
                tell { $0.report(problem.words) }
            }
        }
    }

    /// Whoever left the app is told once they are back, or nobody would see it.
    private func tell(_ words: @escaping (Outcomes) -> Void) {
        if wasAway { tellOnReturn = { [outcomes] in words(outcomes) } } else { words(outcomes) }
    }
}

extension RecordingProblem {
    var words: String {
        switch self {
        case .inCall: String(localized: "You can’t record during a call.")
        case .callTookOver:
            String(localized: "Recording stopped. The call is using the microphone.")
        case .reachedLimit(let bytes):
            String(
                localized:
                    "Recording stopped at the \(Int64(bytes).formatted(.byteCount(style: .memory))) limit."
            )
        case .noMicrophone: String(localized: "Couldn’t record: no microphone found.")
        case .microphoneBusy: String(localized: "Couldn’t record: the microphone is in use.")
        case .microphoneStopped:
            String(localized: "The microphone stopped. The recording was discarded.")
        case .unsupported: String(localized: "This system can’t record audio.")
        case .lost: String(localized: "Couldn’t keep the recording.")
        case .nothingRecorded: String(localized: "Nothing was recorded.")
        case .stillFinishing:
            String(localized: "The last recording is still finishing. Try again in a moment.")
        }
    }
}
