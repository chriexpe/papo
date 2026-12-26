//! What a call needs of the iPhone besides the SDK: the microphone's permission and the one sound
//! session of the app. The app has it from iOS, the tests make it up.

@MainActor
public protocol CallDevice: AnyObject {
    /// Whether the person lets the app use the microphone. iOS asks them the first time.
    func mayUseMicrophone() async -> Bool

    /// Takes the iPhone's sound for a call, before the call opens its microphone and its speaker.
    func takeSound() async

    /// No call needs it any more.
    func giveSoundBack()
}
