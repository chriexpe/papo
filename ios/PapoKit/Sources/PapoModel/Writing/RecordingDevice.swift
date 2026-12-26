//! What recording a voice message needs of the iPhone besides the SDK: iOS's answer about the
//! microphone, and the one sound session of the app. The app has them from iOS, the tests make them up.

/// Whether the person lets the app use the microphone.
public enum MicrophoneAccess: Sendable {
    /// iOS did not ask them yet, which it does only once.
    case unasked
    case allowed
    case refused
}

@MainActor
public protocol RecordingDevice: AnyObject {
    var microphoneAccess: MicrophoneAccess { get }

    /// Has iOS ask the person, and gives whether they allow it.
    func askForMicrophone() async -> Bool

    /// Takes the iPhone's sound, before the microphone is opened. False when something else, such as a
    /// phone call, does not let go of it.
    func takeSound() async -> Bool

    /// The microphone is closed. Also called when `takeSound` gave false.
    func giveSoundBack()
}
