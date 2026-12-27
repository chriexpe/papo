//! The pages of Papo's settings, and the rows on them that the search leads to.

import Foundation

enum SettingsPlace: Hashable {
    case you, profile, privacy, blockedPeople, sessions
    case appearance, background, highlights
    case conversations, general, trustedDomains, diagnostics
    case voice

    var name: String {
        switch self {
        case .you: String(localized: "You")
        case .profile: String(localized: "Profile")
        case .privacy: String(localized: "Privacy and security")
        case .blockedPeople: String(localized: "Blocked people")
        case .sessions: String(localized: "Active sessions")
        case .appearance: String(localized: "Appearance")
        case .background: String(localized: "Background colour")
        case .highlights: String(localized: "Message highlights")
        case .conversations: String(localized: "Conversations")
        case .general: String(localized: "General")
        case .trustedDomains: String(localized: "Trusted domains")
        case .diagnostics: String(localized: "Diagnostics")
        case .voice: String(localized: "Voice and video")
        }
    }
}

/// One row of a page. Each is on its page as `settingsRow`, which the search needs to find it.
enum Setting: Hashable, CaseIterable {
    case presence, photo, banner, displayName, statusMessage, about, typingPhrase
    case blockedPeople, anonymizesAttachments, sessions, changePassword, signOut
    case theme, accent, background, highlights, messageSpacing, groupsMessages, textSize
    case sendsOnReturn, voiceMessages, separatesGifButton, mentionsWhenReplying
    case opensAtNewest, showsTimes, showsAvatars, showsHourglass, showsDescription
    case animatesPictures, compactsVideos, videoSpace, cardLinks
    case testsCamera, cameraBackdrop, blurStrength, cameraQuality
    case inputVolume, microphoneLevel, testsMicrophone, inputMode, automaticSensitivity, sensitivity
    case releaseDelay, talkSide, noiseSuppression, noiseLevel, echoCancellation
    case outputVolume, testSound, joinsWithoutMicrophone
    case language, confirmsLinks, opensLinksInside, trustedDomains
    case connection, reconnect, mediaCache, clearMediaCache, version

    var place: SettingsPlace {
        switch self {
        case .presence: .you
        case .photo, .banner, .displayName, .statusMessage, .about, .typingPhrase: .profile
        case .blockedPeople, .anonymizesAttachments, .sessions, .changePassword, .signOut: .privacy
        case .theme, .accent, .background, .highlights, .messageSpacing, .groupsMessages, .textSize:
            .appearance
        case .sendsOnReturn, .voiceMessages, .separatesGifButton, .mentionsWhenReplying,
            .opensAtNewest, .showsTimes, .showsAvatars, .showsHourglass, .showsDescription,
            .animatesPictures, .compactsVideos, .videoSpace, .cardLinks:
            .conversations
        case .testsCamera, .cameraBackdrop, .blurStrength, .cameraQuality: .voice
        case .inputVolume, .microphoneLevel, .testsMicrophone, .inputMode, .automaticSensitivity,
            .sensitivity, .releaseDelay, .talkSide, .noiseSuppression, .noiseLevel,
            .echoCancellation, .outputVolume, .testSound, .joinsWithoutMicrophone:
            .voice
        case .language, .confirmsLinks, .opensLinksInside, .trustedDomains: .general
        case .connection, .reconnect, .mediaCache, .clearMediaCache, .version: .diagnostics
        }
    }

    var name: String {
        switch self {
        case .presence: String(localized: "Presence")
        case .photo: String(localized: "Photo")
        case .banner: String(localized: "Banner")
        case .displayName: String(localized: "Display name")
        case .statusMessage: String(localized: "Status message")
        case .about: String(localized: "About you")
        case .typingPhrase: String(localized: "Typing phrase")
        case .blockedPeople: SettingsPlace.blockedPeople.name
        case .anonymizesAttachments: String(localized: "Anonymize new attachments")
        case .sessions: SettingsPlace.sessions.name
        case .changePassword: String(localized: "Change password")
        case .signOut: String(localized: "Sign out")
        case .theme: String(localized: "Theme")
        case .accent: String(localized: "Accent")
        case .background: SettingsPlace.background.name
        case .highlights: SettingsPlace.highlights.name
        case .messageSpacing: String(localized: "Message spacing")
        case .groupsMessages: String(localized: "Group consecutive messages")
        case .textSize: String(localized: "Text size")
        case .sendsOnReturn: String(localized: "Enter to send")
        case .voiceMessages: String(localized: "Voice messages")
        case .separatesGifButton: String(localized: "Separate GIF button")
        case .mentionsWhenReplying: String(localized: "Mention when replying")
        case .opensAtNewest: String(localized: "Open at the newest message")
        case .showsTimes: String(localized: "Show times")
        case .showsAvatars: String(localized: "Show avatars")
        case .showsHourglass: String(localized: "Unread hourglass")
        case .showsDescription: String(localized: "Description when opening a channel")
        case .animatesPictures: String(localized: "Animate GIFs and emoji")
        case .compactsVideos: String(localized: "Compact videos")
        case .videoSpace: String(localized: "Video storage")
        case .cardLinks: String(localized: "Links that have a card")
        case .testsCamera: String(localized: "Test camera")
        case .cameraBackdrop: String(localized: "Camera background")
        case .blurStrength: String(localized: "Blur strength")
        case .cameraQuality: String(localized: "Background quality")
        case .inputVolume: String(localized: "Input volume")
        case .microphoneLevel: String(localized: "Level")
        case .testsMicrophone: String(localized: "Test microphone")
        case .inputMode: String(localized: "Input mode")
        case .automaticSensitivity: String(localized: "Automatic sensitivity")
        case .sensitivity: String(localized: "Sensitivity")
        case .releaseDelay: String(localized: "Release delay")
        case .talkSide: String(localized: "Button side")
        case .noiseSuppression: String(localized: "Noise suppression")
        case .noiseLevel: String(localized: "Noise suppression level")
        case .echoCancellation: String(localized: "Echo cancellation")
        case .outputVolume: String(localized: "Output volume")
        case .testSound: String(localized: "Play a test sound")
        case .joinsWithoutMicrophone: String(localized: "Join with the microphone off")
        case .language: String(localized: "Language")
        case .confirmsLinks: String(localized: "Confirm external links")
        case .opensLinksInside: String(localized: "Open links in Papo")
        case .trustedDomains: SettingsPlace.trustedDomains.name
        case .connection: String(localized: "Connection")
        case .reconnect: String(localized: "Reconnect")
        case .mediaCache: String(localized: "Media cache")
        case .clearMediaCache: String(localized: "Clear media cache")
        case .version: String(localized: "Version")
        }
    }

    /// What it does, under the name. Nil where the name says it all.
    var line: String? {
        switch self {
        case .presence: String(localized: "Available, away or busy")
        case .photo: String(localized: "The picture beside your name")
        case .banner: String(localized: "The wide picture at the top of your profile")
        case .anonymizesAttachments:
            String(localized: "Pictures, audio and video: only the media, under a random name")
        case .highlights: String(localized: "Colours of mentions and replies")
        case .sendsOnReturn: String(localized: "The keyboard’s return key sends")
        case .voiceMessages: String(localized: "The mic beside an empty message field")
        case .separatesGifButton: String(localized: "Beside the emoji button, not inside its panel")
        case .opensAtNewest: String(localized: "Off, you return where you left")
        case .showsHourglass: String(localized: "Blocks of skipped messages")
        case .showsDescription: String(localized: "Shows for six seconds")
        case .animatesPictures: String(localized: "Off, a GIF moves only when you open it")
        case .compactsVideos: String(localized: "For videos you attach from now on")
        case .videoSpace:
            String(localized: "Space for videos you’ve watched. Bigger videos still play.")
        case .testsCamera:
            String(
                localized:
                    "The camera turns on only while you test it here. Others see your picture the right way round."
            )
        case .cameraBackdrop:
            String(
                localized: "Processed on this device. Parts of your surroundings may still show.")
        case .cameraQuality:
            String(localized: "Lighter is easiest on the battery; Full looks best.")
        case .microphoneLevel: String(localized: "Speak to see it move.")
        case .automaticSensitivity: String(localized: "Papo decides when you are speaking.")
        case .sensitivity: String(localized: "Sound under the mark is not sent.")
        case .releaseDelay: String(localized: "Keeps the mic open after you let go.")
        case .talkSide: String(localized: "Hold to talk floats on this edge during calls.")
        case .outputVolume: String(localized: "For one person’s own volume, tap them in a call.")
        case .language: String(localized: "Opens iPhone’s Settings")
        case .confirmsLinks: String(localized: "Ask before opening a site")
        case .opensLinksInside: String(localized: "Off, they open in your browser")
        case .clearMediaCache: String(localized: "Media will download again")
        case .displayName, .statusMessage, .about, .typingPhrase, .blockedPeople, .sessions,
            .changePassword, .signOut, .theme, .accent, .background, .messageSpacing,
            .groupsMessages, .textSize, .mentionsWhenReplying, .showsTimes, .showsAvatars,
            .cardLinks, .trustedDomains, .connection, .reconnect, .mediaCache, .version:
            nil
        case .blurStrength, .inputVolume, .testsMicrophone, .inputMode, .noiseSuppression,
            .noiseLevel,
            .echoCancellation, .testSound, .joinsWithoutMicrophone:
            nil
        }
    }
}
