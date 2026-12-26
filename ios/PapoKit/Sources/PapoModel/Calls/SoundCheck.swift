//! The settings' tests of the microphone and the speaker, outside a call and during one. The engine
//! runs them; this knows which one is on, asks for the microphone, and has the iPhone's sound for them
//! only while they need it.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class SoundCheck {
    public enum Problem: Equatable, Sendable {
        /// The person does not let the app use the microphone.
        case microphoneRefused
        case soundFailed
    }

    /// The microphone is open, or about to be.
    public private(set) var isListening = false
    /// How loud it is of what a call would send, in dBov. Nil while nothing is measured.
    public private(set) var level: Int8?
    public private(set) var isPlaying = false
    /// Of the last test, until the next one.
    public private(set) var problem: Problem?

    private let tests: any FfiDeviceTestsProtocol
    private let device: any SoundDevice
    @ObservationIgnored private var settings = defaultCallSettings()
    @ObservationIgnored private var microphone: FfiMicrophoneTest?
    @ObservationIgnored private var sound: FfiTestSound?
    /// Count the tests, so that one that was stopped on its way does not begin after all.
    @ObservationIgnored private var listening = 0
    @ObservationIgnored private var playing = 0
    @ObservationIgnored private var hasSound = false

    /// Goes by the SDK's settings until it adopts the person's.
    public init(tests: any FfiDeviceTestsProtocol, device: any SoundDevice) {
        self.tests = tests
        self.device = device
    }

    isolated deinit { stop() }

    /// Opens the microphone and measures until `stopListening`.
    public func listen() async {
        guard !isListening else { return }
        (isListening, problem) = (true, nil)
        listening += 1
        let test = listening
        let mayListen = await device.mayUseMicrophone()
        guard test == listening else { return }
        guard mayListen else {
            (isListening, problem) = (false, .microphoneRefused)
            return
        }
        await takeSound()
        guard test == listening else { return settle() }
        openMicrophone()
    }

    public func stopListening() {
        listening += 1
        isListening = false
        closeMicrophone()
        settle()
    }

    /// Plays the test sound once, as loud as a call.
    public func play() async {
        guard !isPlaying else { return }
        (isPlaying, problem) = (true, nil)
        playing += 1
        let test = playing
        await takeSound()
        guard test == playing else { return settle() }
        do {
            let sound = try tests.playTestSound(outputVolumePercent: settings.outputVolumePercent)
            self.sound = sound
            // Throws when it was stopped, which is no news.
            try? await sound.waitFinished()
        } catch {
            problem = .soundFailed
        }
        guard test == playing else { return }
        (isPlaying, sound) = (false, nil)
        settle()
    }

    /// Ends both. The person left, or iOS needs the sound for something else.
    public func stop() {
        playing += 1
        isPlaying = false
        sound?.stop()
        sound = nil
        stopListening()
    }

    /// Both tests go by these from now on. A sound that plays already stays as loud as it is.
    public func adopt(_ settings: FfiCallSettings) {
        let last = self.settings
        self.settings = settings
        if settings.noiseSuppression != last.noiseSuppression
            || settings.noiseSuppressionLevel != last.noiseSuppressionLevel
        {
            reopenMicrophone()
        } else if settings.inputVolumePercent != last.inputVolumePercent {
            microphone?.setInputVolume(percent: settings.inputVolumePercent)
        }
    }

    /// A test keeps the microphone that it began with, also when headphones bring another.
    public func reopenMicrophone() {
        guard microphone != nil else { return }
        closeMicrophone()
        openMicrophone()
    }

    private func openMicrophone() {
        let test = tests.testMicrophone(
            inputVolumePercent: settings.inputVolumePercent,
            noiseSuppression: settings.noiseSuppression,
            noiseSuppressionLevel: settings.noiseSuppressionLevel)
        microphone = test
        Task { [weak self] in
            // Nothing comes any more once it is stopped.
            while let reading = try? await test.next() {
                self?.show(reading, of: test)
            }
        }
    }

    private func closeMicrophone() {
        microphone?.stop()
        (microphone, level) = (nil, nil)
    }

    private func show(_ reading: FfiMicrophoneLevel, of test: FfiMicrophoneTest) {
        guard test === microphone, level != reading.levelDbov else { return }
        level = reading.levelDbov
    }

    private func takeSound() async {
        hasSound = true
        await device.takeSound()
    }

    private func settle() {
        guard hasSound, !isListening, !isPlaying else { return }
        hasSound = false
        device.giveSoundBack()
    }
}
