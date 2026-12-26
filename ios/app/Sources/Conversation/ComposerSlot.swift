//! The place at the end of the field: Send once there is something to send, and until then the
//! microphone, unless the person turned voice messages off.

import PapoModel
import SwiftUI

struct ComposerSlot: View {
    let composer: Composer
    let send: () -> Void
    let record: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let isRecording = model.voice.isRecording(in: composer)
        let isEmpty = !composer.canSend && !composer.isSending
        let hasMicrophone = isRecording || isEmpty && model.settings.offersVoiceMessages
        ZStack {
            SendButton(
                isReady: composer.canSend && !isRecording,
                isSending: composer.isSending && !isRecording, action: send)
            if hasMicrophone {
                RecordButton(
                    recorder: model.voice, isRecording: isRecording, start: record
                )
                .transition(.composerFace(reducesMotion: reducesMotion))
            }
        }
        .animation(.composerFace, value: hasMicrophone)
    }
}
