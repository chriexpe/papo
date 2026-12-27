import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct FilmCuttingTests {
    /// Runs `body` with a film of fifteen seconds in the message's field, with a keyframe every five. Every
    /// try to cut it fails.
    private func withFilm(
        copyable: Bool = true,
        _ body: @MainActor (FfiProductionProof, Composer, DraftAttachment) async throws -> Void
    ) async throws {
        let open: OpenProof = { directory, config, store in
            try .openWithVideoFacts(
                directory: directory, config: config, store: store, copyable: copyable)
        }
        try await withProof(open: open) { proof in
            let session = try await proof.login(server: .primary)
            try await session.online()
            let composer = try proof.composer(session)
            await composer.load()
            let film = try await composer.attached("trip.mp4", proofVideo())
            try await body(proof, composer, film)
        }
    }

    private func cutting(copyable: Bool = true) async throws -> AttachmentCutting? {
        var cutting: AttachmentCutting?
        try await withFilm(copyable: copyable) { _, composer, film in
            cutting = await composer.cutting(of: film)
        }
        return cutting
    }

    private func film() async throws -> FilmCutting {
        guard case .film(let film) = try await cutting() else { throw NeverHappened(line: #line) }
        return film
    }

    private func range(_ start: UInt64, _ end: UInt64) -> FfiTrimRange {
        FfiTrimRange(startUs: start * 1_000_000, endUs: end * 1_000_000)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmBeginsAtTheKeyframeBeforeTheChosenStart() async throws {
        let film = try await film()
        #expect(film.grid.durationUs() == 15_000_000)
        #expect(film.earlierStartUs(of: range(7, 12)) == 5_000_000)
        #expect(film.earlierStartUs(of: range(5, 12)) == nil, "it can begin right there")
        #expect(film.earlierStartUs(of: range(0, 12)) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func lessOfAFilmIsASmallerFile() async throws {
        let film = try await film()
        let part = try #require(film.estimatedBytes(of: range(5, 10)))
        let more = try #require(film.estimatedBytes(of: range(5, 15)))
        #expect(part > 0 && part < more && more < UInt64(proofVideo().count))
    }

    @Test(.timeLimit(.minutes(1)))
    func lessThanAMomentCannotBeKept() async throws {
        let film = try await film()
        #expect(film.isPossible(range(5, 6)))
        #expect(!film.isPossible(FfiTrimRange(startUs: 5_000_000, endUs: 5_050_000)))
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmThatCannotBeCopiedIsNotOfferedToBeCut() async throws {
        #expect(try await cutting(copyable: false) == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmWhoseCutFailsStaysInTheFieldAndCanGoWhole() async throws {
        try await withFilm { _, composer, film in
            var options = film.options
            options.kept = range(5, 10)
            composer.apply(options, to: film)
            #expect(film.preparation == .underWay)
            composer.send()
            try await eventually { composer.problem != nil }
            #expect(composer.problem == .cutFailed)
            #expect(composer.draft.attachments.map(\.id) == [film.id])
            #expect(film.preparation == .failed)

            options.kept = nil
            composer.apply(options, to: film)
            #expect(film.preparation == nil)
            let sent = try #require(await composer.sentFiles(in: composer.session).first)
            #expect(sent.originalFileName == "trip.mp4")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmOfAStoredDraftIsCutBeforeItIsSentToo() async throws {
        try await withFilm { proof, composer, film in
            var options = film.options
            options.kept = range(5, 10)
            composer.apply(options, to: film)
            await composer.saveNow()

            let later = try proof.composer(composer.session)
            await later.load()
            let restored = try #require(later.draft.attachments.first)
            #expect(restored.preparation != nil)
            later.send()
            try await eventually { later.problem == .cutFailed }
            #expect(later.draft.attachments.map(\.id) == [restored.id])
        }
    }
}
