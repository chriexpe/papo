//! The voice channel of the tests' server: who sits in it, who talks, and the side that answers when
//! the app calls, which runs in the tests on a call engine of its own. Also iOS's questions about
//! the microphone and the camera.

import PapoFFI
import PapoNative
import XCTest

extension Journey {
    func allowTheMicrophone() { allow("the microphone") }

    func allowTheCamera() { allow("the camera") }

    /// Answers iOS's own question about it, which it asks only once on a device.
    private func allow(_ device: String) {
        // iOS 27 lists the button twice.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            .buttons["Allow"].firstMatch
        guard allow.waitForExistence(timeout: 15) else { return }
        keep("iOS asks for \(device)")
        allow.tap()
    }
}

extension LoopbackServer {
    static let voiceChannel = "boundary-voice"

    /// From now on a call that the app joins connects: it hears a tone, and sees whoever sits there
    /// with a camera or a screen.
    func answerCalls() {
        XCTAssert(
            papo_ios_answer_calls(FfiConverterTypeFfiProductionProof_lower(proof)),
            "the tests' own call engine answers")
    }

    /// Puts one of the others into the voice channel, or changes what they do there.
    func seat(
        _ member: UInt32, isMuted: Bool = false, showsCamera: Bool = false,
        sharesScreen: Bool = false
    ) async throws {
        try await proof.seatInVoice(
            server: .primary, member: member, isMuted: isMuted, showsCamera: showsCamera,
            sharesScreen: sharesScreen)
    }

    /// These talk from now on, and nobody else.
    func talk(_ members: UInt32...) async throws {
        try await proof.talkInVoice(server: .primary, members: members)
    }
}
