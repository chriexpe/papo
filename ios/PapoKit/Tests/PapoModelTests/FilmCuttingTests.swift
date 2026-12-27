import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct FilmCuttingTests {
    /// Runs `body` with a film of fifteen seconds in the message's field, with a keyframe every five. Every
    /// try to cut it fails.
    private func withFilm(
        copyable: Bool = true, encodes: Bool = false, dataTracks: UInt16 = 0,
        _ body: @MainActor (FfiProductionProof, Composer, DraftAttachment) async throws -> Void
    ) async throws {
        let open: OpenProof = { directory, config, store in
            try .openWithVideoFacts(
                directory: directory, config: config, store: store, copyable: copyable,
                encodes: encodes, dataTracks: dataTracks)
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

    private func cutting(
        copyable: Bool = true, encodes: Bool = false, dataTracks: UInt16 = 0
    ) async throws -> AttachmentCutting? {
        var cutting: AttachmentCutting?
        try await withFilm(copyable: copyable, encodes: encodes, dataTracks: dataTracks) {
            _, composer, film in
            cutting = await composer.cutting(of: film)
        }
        return cutting
    }

    private func film(copyable: Bool = true, encodes: Bool = false, dataTracks: UInt16 = 0)
        async throws -> FilmCutting
    {
        guard
            case .film(let film) = try await cutting(
                copyable: copyable, encodes: encodes, dataTracks: dataTracks)
        else {
            throw NeverHappened(line: #line)
        }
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
    func aFilmBeginsRightAtTheChosenStartWhereItIsEncodedAgain() async throws {
        #expect(try await !film().offersExact(range(7, 12)), "this device cannot encode")
        var film = try await film(encodes: true)
        #expect(film.offersExact(range(7, 12)) && film.obstacle(range(7, 12)) == nil)
        #expect(!film.offersExact(range(5, 12)), "it begins there without that")
        film.isExact = true
        #expect(film.earlierStartUs(of: range(7, 12)) == nil && film.isPossible(range(7, 12)))
    }

    @Test(.timeLimit(.minutes(1)))
    func tracksThatOnlyGoWithTheMetadataRuleAnExactCutOut() async throws {
        var film = try await film(encodes: true, dataTracks: 1)
        #expect(!film.offersExact(range(7, 12)) && film.obstacle(range(7, 12)) == .tracks)
        film.removesMetadata = true
        #expect(film.offersExact(range(7, 12)) && film.obstacle(range(7, 12)) == nil)

        // The metadata is to stay after all.
        film.isExact = true
        film.removesMetadata = false
        #expect(film.offersExact(range(7, 12)) && !film.isPossible(range(7, 12)), "to turn it off")
    }

    @Test(.timeLimit(.minutes(1)))
    func optionsThatRuleAnExactCutOutGoWithoutIt() async throws {
        try await withFilm(encodes: true, dataTracks: 1) { _, composer, file in
            guard case .film(let film) = await composer.cutting(of: file) else {
                Issue.record("it cannot be cut")
                return
            }
            var options = file.options
            (options.kept, options.isCutExact) = (range(7, 12), true)
            options.removeMetadata(true)
            #expect(film.possible(options).isCutExact)
            options.removeMetadata(false)
            #expect(!film.possible(options).isCutExact)
            #expect(film.possible(options).kept == range(7, 12), "it is still cut")
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmThatCannotBeCopiedIsEncodedAgainWhereThatIsPossible() async throws {
        var film = try await film(copyable: false, encodes: true)
        #expect(!film.canBeCopied && !film.offersExact(range(5, 10)), "there is no choice")
        #expect(!film.isPossible(range(5, 10)))
        film.isExact = true
        #expect(film.isPossible(range(5, 10)))
    }

    @Test(.timeLimit(.minutes(1)))
    func anExactCutIsStoredWithTheDraft() async throws {
        try await withFilm(encodes: true) { proof, composer, film in
            var options = film.options
            options.kept = range(7, 12)
            options.isCutExact = true
            composer.apply(options, to: film)
            #expect(film.options.applied(to: defaultAttachmentEdit()).cut == .exact)
            await composer.saveNow()
            let later = try proof.composer(composer.session)
            await later.load()
            #expect(later.draft.attachments.first?.options.isCutExact == true)
        }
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
