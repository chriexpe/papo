//! What a call is called and what it says, in the person's language: on the row under the title, on its
//! own page and in Chats.

import PapoFFI
import PapoModel
import SwiftUI

extension CallLine {
    var words: String {
        switch self {
        case .trouble(let trouble): trouble.words
        case .talking(let person, let count):
            String(localized: "\(person.shownName) is talking · \(count) here")
        case .here(let count): String(localized: "\(count) here")
        case .alone: String(localized: "You are here")
        }
    }

    var colour: Color {
        if case .trouble(let trouble) = self { trouble.colour } else { .papoMuted }
    }

    /// Whether something is on its way that the person waits for.
    var isBusy: Bool {
        if case .trouble(let trouble) = self { trouble != .weak } else { false }
    }
}

extension FfiCallTrouble {
    var words: String {
        switch self {
        case .connecting: String(localized: "Connecting…")
        case .reconnecting: String(localized: "Reconnecting…")
        case .weak: String(localized: "Weak connection")
        }
    }

    var colour: Color { self == .connecting ? .papoMuted : .papoWarningText }
}

extension FfiCallSetback {
    var words: String {
        switch self {
        case .cantJoin: String(localized: "You can’t join this call.")
        case .full: String(localized: "This call is full.")
        case .failed: String(localized: "Couldn’t connect")
        case .lost: String(localized: "Lost the connection")
        case .removed: String(localized: "You were removed from the call")
        case .accessChanged: String(localized: "Your access to this call changed")
        case .closed: String(localized: "This call was closed")
        case .unexpected: String(localized: "The call ended unexpectedly")
        }
    }
}

extension CallNotice {
    var words: String {
        switch self {
        case .noMicrophone: String(localized: "No microphone found. You can listen.")
        case .noProcessing:
            String(
                localized: "Noise suppression and echo cancellation are off for this call.")
        case .noSpeechDetection:
            String(
                localized:
                    "Automatic speech detection failed; your microphone is sending continuously.")
        case .noCamera: String(localized: "The camera couldn’t start.")
        case .cameraIsBusy: String(localized: "Another app is using the camera.")
        case .screenIsNotShared: String(localized: "Your screen couldn’t be shared.")
        }
    }
}

extension FfiCallPerson {
    var shownName: String {
        if isYou { return String(localized: "You") }
        return name ?? String(localized: "Someone")
    }

    /// What their picture is drawn from while they have none of their own: also for you, whose picture
    /// looks as it does everywhere else.
    var nameOfPicture: String { name ?? shownName }

    /// Their name, and what the ring and the marks around their picture say.
    var spoken: String {
        let state: String? =
            switch audio {
            case .soundOff: String(localized: "sound off")
            case .micOff: String(localized: "microphone off")
            case .heard: isTalking ? String(localized: "speaking") : nil
            }
        let camera = showsCamera ? String(localized: "camera on") : nil
        let screen = sharesScreen ? String(localized: "sharing their screen") : nil
        return [shownName, state, camera, screen].compactMap(\.self).joined(separator: ", ")
    }
}

extension AppModel {
    /// The name of a voice channel, also while its account is not open.
    func channelName(of place: CallPlace) -> String {
        let channel = open[place.account]?.channels.channels.first { $0.id == place.channelId }
        return channel?.name ?? String(localized: "Voice channel")
    }
}
