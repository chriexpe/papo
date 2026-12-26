//! What a call and a test of the sound need of the iPhone besides the SDK: the permissions, and the one
//! sound session of the app. The app has them from iOS, the tests make them up.

@MainActor
public protocol SoundDevice: AnyObject {
    /// Whether the person lets the app use the microphone. iOS asks them the first time.
    func mayUseMicrophone() async -> Bool

    /// Takes the iPhone's sound for a call, before the call opens its microphone and its speaker.
    func takeSound() async

    /// No call needs it any more.
    func giveSoundBack()
}

@MainActor
public protocol CallDevice: SoundDevice {
    /// Whether the person lets the app use the camera. iOS asks them the first time.
    func mayUseCamera() async -> Bool
}
