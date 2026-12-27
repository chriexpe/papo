import Foundation
import PapoFFI
import Testing

@testable import PapoModel

/// A sent message whose film is still being fetched or changed.
@MainActor
@Suite struct AwaitedMessageTests {
    @Test(.timeLimit(.minutes(1)))
    func aMessageComesBackWhenItsVideoTurnsOutToBeTooLarge() async throws {
        try await withFilm(encodes: true) { _, composer, film in
            composer.remove(film)
            let gate = Gate()
            composer.attach(name: "party.mp4") {
                await gate.pass()
                return PickedFile(name: "party.mp4", bytes: .oversizedVideo)
            }
            composer.send()
            #expect(composer.isSending)
            await gate.open()
            try await eventually { !composer.isSending }
            #expect(composer.problem == .oversized)
            #expect(composer.draft.attachments.map(\.name) == ["party.mp4"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmIsTriedAgainOnceThePersonIsBack() async throws {
        let attendance = AppAttendance()
        try await withFilm(encodes: true, attendance: attendance) { _, composer, film in
            var options = film.options
            options.kept = FfiTrimRange(startUs: 5_000_000, endUs: 10_000_000)
            composer.apply(options, to: film)
            // Not because the person left.
            try await eventually { film.preparation == .failed }

            // Begun while nobody is there, and the encoder is refused then.
            attendance.left()
            composer.prepareAgain(film)
            composer.send()
            try await Task.sleep(for: .milliseconds(50))
            #expect(film.preparation?.isUnderWay == true && composer.isSending)
            #expect(composer.awaitedShare != nil)
            attendance.returned()
            try await eventually { composer.problem == .cutFailed }
            #expect(
                composer.draft.attachments.map(\.id) == [film.id] && composer.awaitedShare == nil)
        }
    }

    /// Sends "Soup" with a film that arrives once the gate opens, and types "And bread" after it.
    private func withWaiting(
        _ bytes: Data = proofVideo(),
        _ body: @MainActor (FfiProductionProof, Composer, Gate) async throws -> Void
    ) async throws {
        try await withFilm(encodes: true) { proof, composer, film in
            composer.remove(film)
            let gate = Gate()
            composer.editText { $0.edit(to: "Soup") }
            composer.attach(name: "party.mp4") {
                await gate.pass()
                return PickedFile(name: "party.mp4", bytes: bytes)
            }
            composer.send()
            composer.editText { $0.edit(to: "And bread") }
            try await body(proof, composer, gate)
        }
    }

    /// What a field shows that opens now, as after the app was ended.
    private func stored(_ proof: FfiProductionProof, _ composer: Composer) async throws
        -> MessageDraft
    {
        let later = try proof.composer(composer.session)
        await later.load()
        return later.draft
    }

    @Test(.timeLimit(.minutes(1)))
    func aWaitingMessageIsStoredWithWhatIsWrittenMeanwhile() async throws {
        try await withWaiting { proof, composer, gate in
            #expect(composer.awaitedShare == 0)
            await composer.saveNow()
            #expect(composer.isSending, "saving does not wait for the film")
            let text = try await stored(proof, composer).text.text
            #expect(text.contains("Soup") && text.contains("And bread"))
            await gate.open()
            try await eventually { !composer.isSending }
            #expect(composer.problem == nil && composer.awaitedShare == nil)
            await composer.saveNow()
            let left = try await stored(proof, composer)
            #expect(left.text.text == "And bread" && left.attachments.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatCannotGoIsHeldWhenSomethingWasWrittenMeanwhile() async throws {
        try await withWaiting(.oversizedVideo) { _, composer, gate in
            await gate.open()
            try await eventually { !composer.isSending }
            #expect(composer.problem == .oversized && composer.heldCount == 1)
            #expect(composer.draft.text.text == "And bread")
            await composer.restoreHeld()
            #expect(composer.heldCount == 0)
            #expect(composer.draft.attachments.map(\.name) == ["party.mp4"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aDiscardedMessageIsNotStoredAnyMore() async throws {
        try await withWaiting(.oversizedVideo) { proof, composer, gate in
            await composer.saveNow()
            await gate.open()
            try await eventually { !composer.isSending }
            composer.discardHeld()
            await composer.saveNow()
            let left = try await stored(proof, composer)
            #expect(left.text.text == "And bread" && left.attachments.isEmpty)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aWaitingMessageCanBeTakenBack() async throws {
        try await withWaiting { proof, composer, gate in
            let before = try await proof.requestCounts(server: .primary).outgoingRequests
            composer.takeBack()
            #expect(!composer.isSending && composer.awaitedShare == nil && composer.problem == nil)
            let text = composer.draft.text.text
            #expect(text.contains("Soup") && text.contains("And bread"))
            #expect(composer.draft.attachments.map(\.name) == ["party.mp4"])

            await gate.open()
            try await eventually {
                if case .ready = composer.draft.attachments.first?.state { true } else { false }
            }
            await composer.saveNow()
            let left = try await stored(proof, composer)
            #expect(left.text.text == text && left.attachments.count == 1)
            let after = try await proof.requestCounts(server: .primary).outgoingRequests
            #expect(after == before, "nothing was sent")
        }
    }

    /// Fetching a film from iCloud does not stop at once.
    @Test(.timeLimit(.minutes(1)))
    func theNextMessageDoesNotWaitForAFilmThatWasTakenOut() async throws {
        try await withWaiting { _, composer, gate in
            composer.takeBack()
            composer.remove(composer.draft.attachments[0])
            composer.send()
            try await eventually { !composer.isSending }
            #expect(composer.problem == nil && composer.draft.isEmpty && composer.heldCount == 0)
            await gate.open()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aMessageThatWasTakenBackIsHeldWhenItDoesNotFit() async throws {
        try await withWaiting { _, composer, gate in
            for index in 1...Int(messageAttachmentLimit()) {
                composer.attach(name: "\(index).txt") {
                    PickedFile(name: "\(index).txt", bytes: Data("crumb".utf8))
                }
            }
            composer.takeBack()
            #expect(composer.problem == .notRestored && composer.heldCount == 1)
            #expect(composer.draft.text.text == "And bread" && !composer.isSending)
            await gate.open()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func filesThatTurnOutTooLargeTogetherComeBackAllOfThem() async throws {
        try await withFilm { _, composer, film in
            composer.remove(film)
            let gate = Gate()
            let half = Int(attachmentLimitBytes()) * 3 / 5
            for name in ["one.mp4", "two.mp4"] {
                composer.attach(name: name) {
                    await gate.pass()
                    return PickedFile(name: name, bytes: .video(ofBytes: half))
                }
            }
            composer.send()
            await gate.open()
            try await eventually { !composer.isSending }
            #expect(composer.problem == .tooLargeTogether)
            #expect(composer.draft.attachments.map(\.name) == ["one.mp4", "two.mp4"])
            composer.send()
            #expect(composer.problem == .tooLargeTogether && !composer.isSending)
        }
    }
}
