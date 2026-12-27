//! What is said about a call once, wherever the person is: that iOS keeps the microphone or the
//! camera from Papo, what is wrong with either or with the sound, and for VoiceOver how it goes. How the last call ended is said until
//! the person moves on.

import PapoFFI
import PapoModel
import SwiftUI

extension View {
    /// For the one view that every screen is in.
    func tellsCallNews() -> some View { modifier(CallNews()) }
}

private struct CallNews: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onChange(of: model.navigation.position) { model.call.forgetPast() }
            .onChange(of: model.call.missesMicrophone) { _, isMissing in
                guard isMissing else { return }
                model.call.missesMicrophone = false
                model.outcomes.reportRefusal(
                    String(
                        localized:
                            "iPhone’s Settings don’t let Papo use the microphone. You can listen."))
            }
            .onChange(of: model.call.missesCamera) { _, isMissing in
                guard isMissing else { return }
                model.call.missesCamera = false
                model.outcomes.reportRefusal(
                    String(localized: "iPhone’s Settings don’t let Papo use the camera."))
            }
            .onChange(of: model.screenSharing.hasFailed) { _, hasFailed in
                guard hasFailed else { return }
                model.screenSharing.hasFailed = false
                model.outcomes.mention(CallNotice.screenIsNotShared.words)
            }
            .onChange(of: model.call.trouble) { _, trouble in
                // Connecting is what the person just asked for.
                if let trouble, trouble != .connecting { speak(trouble.words) }
            }
            .onChange(of: model.call.phase) { before, _ in
                // Another call may go on that the person did not get away from.
                if case .on(let place) = before, let setback = model.call.after(place)?.setback {
                    speak(setback.words)
                }
            }
    }
}

extension AppModel {
    func followCallNotices() async throws {
        try await CallNotice.follow(client) { [outcomes] notice in
            outcomes.mention(notice.words)
        }
    }
}
