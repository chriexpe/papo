//! Captures the screen of this iPhone for a call: iOS's own panel asks the person, and what they agreed
//! to is captured until the call lets go of it, also while they are in other apps. How each picture gets
//! into the call is `ScreenFrames`'s, and when to share is `ScreenSharing`'s.
//!
//! ScreenCaptureKit is on the iPhone from iOS 27 on. HAS_SCREEN_CAPTURE, from project.yml, says that this
//! Xcode has it too.

import PapoFFI
import PapoModel

/// Nil where iOS has no way to do it from within an app.
func screenCapture() -> (any ScreenCapture)? {
    #if HAS_SCREEN_CAPTURE
        if #available(iOS 27, *) { return ScreenCapturing() }
    #endif
    return nil
}

#if HAS_SCREEN_CAPTURE
    import ScreenCaptureKit

    @available(iOS 27, *)
    private final class ScreenCapturing: NSObject, ScreenCapture {
        /// A call has its own buttons for the microphone and the camera.
        private static var panel: SCContentSharingPickerConfiguration {
            var panel = SCContentSharingPickerConfiguration()
            panel.showsMicrophoneControl = false
            panel.showsCameraControl = false
            return panel
        }

        private enum Failure: Error {
            case panelDidNotOpen, noScreen
        }

        /// Waits for the person's answer.
        private var answer: CheckedContinuation<SCContentFilter?, any Error>?
        /// By their output. A share that takes the place of another begins before that one ends.
        private var captures: [UUID: Capture] = [:]

        private struct Capture {
            let stream: SCStream
            /// The stream does not promise to keep it.
            let output: ScreenFrames
            let ended: (_ byPerson: Bool) -> Void
        }

        func begin(ended: @escaping @MainActor (_ byPerson: Bool) -> Void) async throws
            -> FfiScreenSource?
        {
            defer { rest() }
            guard let filter = try await ask() else { return nil }
            guard let output = ScreenFrames(letGo: { [weak self] in self?.letGo(of: $0) }) else {
                throw Failure.noScreen
            }
            let stream = SCStream(
                filter: filter, configuration: Self.configuration(for: filter), delegate: self)
            // iOS may end it as soon as it began.
            captures[output.id] = Capture(
                stream: stream, output: output, ended: ended)
            do {
                try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
                try await start(stream)
            } catch {
                captures[output.id] = nil
                output.source.release()
                throw error
            }
            guard captures[output.id] != nil else {
                // It is over already, which was told.
                output.source.release()
                return nil
            }
            return output.source
        }

        // MARK: Asking

        private func ask() async throws -> SCContentFilter? {
            answer(with: .success(nil))
            let picker = SCContentSharingPicker.shared
            picker.defaultConfiguration = Self.panel
            // Once, however often the person is asked.
            picker.remove(self)
            picker.add(self)
            picker.isActive = true
            return try await withCheckedThrowingContinuation { answer in
                self.answer = answer
                picker.present()
            }
        }

        private func answer(with result: sending Result<SCContentFilter?, any Error>) {
            answer?.resume(with: result)
            answer = nil
        }

        /// The person chose, either when they were asked or in iOS's own controls of a capture.
        private func chose(_ filter: sending SCContentFilter, for stream: ObjectIdentifier?) {
            if answer != nil { return answer(with: .success(filter)) }
            let capture = captures.values.first { ObjectIdentifier($0.stream) == stream }
            guard let stream = capture?.stream else { return }
            stream.updateConfiguration(Self.configuration(for: filter)) { @Sendable _ in }
            stream.updateContentFilter(filter) { @Sendable _ in }
        }

        /// iOS offers its panel for as long as something is captured or asked.
        private func rest() {
            guard captures.isEmpty, answer == nil else { return }
            SCContentSharingPicker.shared.isActive = false
        }

        // MARK: Capturing

        /// iOS scales the screen to this size, which is the largest that a call sends. Neither the kind
        /// of the pictures nor how many come can be chosen on the iPhone.
        private static func configuration(for filter: SCContentFilter) -> SCStreamConfiguration {
            let configuration = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            let size = CGSize(
                width: filter.contentRect.width * scale, height: filter.contentRect.height * scale)
            guard size.width > 0, size.height > 0 else { return configuration }
            let share = min(
                1, 1920 / max(size.width, size.height), 1080 / min(size.width, size.height))
            // Colours are stored for two pixels at a time.
            configuration.width = Int(size.width * share / 2) * 2
            configuration.height = Int(size.height * share / 2) * 2
            return configuration
        }

        private func start(_ stream: SCStream) async throws {
            try await withCheckedThrowingContinuation {
                (started: CheckedContinuation<Void, any Error>) in
                stream.startCapture { @Sendable error in
                    if let error {
                        started.resume(throwing: error)
                    } else {
                        started.resume()
                    }
                }
            }
        }

        /// Nobody holds the screen any more, so iOS must not go on capturing it.
        private func letGo(of output: UUID) {
            guard let capture = captures.removeValue(forKey: output) else { return }
            capture.stream.stopCapture { @Sendable _ in }
            rest()
        }

        private func stopped(_ stream: ObjectIdentifier, byPerson: Bool) {
            let capture = captures.first { ObjectIdentifier($0.value.stream) == stream }
            guard let capture else { return }
            captures[capture.key] = nil
            capture.value.ended(byPerson)
            rest()
        }

        /// The person ended it in iOS's own controls.
        nonisolated private static func isFromPerson(_ error: any Error) -> Bool {
            let reason = error as NSError
            return reason.domain == SCStreamError.errorDomain
                && reason.code == SCStreamError.Code.userStopped.rawValue
        }
    }

    @available(iOS 27, *)
    extension ScreenCapturing: SCContentSharingPickerObserver {
        nonisolated func contentSharingPicker(
            _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter,
            for stream: SCStream?
        ) {
            // Nobody else has it.
            nonisolated(unsafe) let filter = filter
            let stream = stream.map { ObjectIdentifier($0) }
            Task { @MainActor in self.chose(filter, for: stream) }
        }

        nonisolated func contentSharingPicker(
            _ picker: SCContentSharingPicker, didCancelFor stream: SCStream?
        ) {
            Task { @MainActor in self.answer(with: .success(nil)) }
        }

        nonisolated func contentSharingPickerStartDidFailWithError(_ error: any Error) {
            Task { @MainActor in self.answer(with: .failure(Failure.panelDidNotOpen)) }
        }
    }

    @available(iOS 27, *)
    extension ScreenCapturing: SCStreamDelegate {
        nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
            let byPerson = Self.isFromPerson(error)
            let stream = ObjectIdentifier(stream)
            Task { @MainActor in self.stopped(stream, byPerson: byPerson) }
        }
    }
#endif
