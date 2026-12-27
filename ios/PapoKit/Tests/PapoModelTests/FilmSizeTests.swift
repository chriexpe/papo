import Foundation
import PapoFFI
import Testing

@testable import PapoModel

@MainActor
@Suite struct FilmSizeTests {
    private let wholeBytes = UInt64(proofVideo().count)
    /// What comes of a film that is changed.
    private let smallBytes = UInt64(proofSmallVideo().count)

    private func cutting(of film: DraftAttachment, in composer: Composer) async throws
        -> FilmCutting
    {
        guard case .film(let cutting) = await composer.cutting(of: film) else {
            throw NeverHappened(line: #line)
        }
        return cutting
    }

    /// Makes the film smaller in this way.
    private func change(
        _ film: DraftAttachment, in composer: Composer, _ choose: (inout FilmCutting) -> Void
    ) async throws {
        var cutting = try await cutting(of: film, in: composer)
        choose(&cutting)
        var options = film.options
        options.size = cutting.askedSize
        composer.apply(options, to: film)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmCanBeMadeSmallerOnlyWhereThisDeviceEncodes() async throws {
        try await withFilm { _, composer, film in
            let cutting = try await cutting(of: film, in: composer)
            #expect(cutting.ways.isEmpty)
        }
        try await withFilm(encodes: true) { _, composer, film in
            let cutting = try await cutting(of: film, in: composer)
            #expect(cutting.ways == FilmSize.Way.allCases)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func everyWaySaysWhatComesOfIt() async throws {
        try await withFilm(encodes: true) { _, composer, film in
            var cutting = try await cutting(of: film, in: composer)
            #expect(cutting.outcome(nil) == .asItIs(originalBytes: wholeBytes))
            cutting.choose(.smaller)
            guard case .smaller = cutting.outcome(nil) else {
                Issue.record("it says \(String(describing: cutting.outcome(nil)))")
                return
            }
            #expect(cutting.isPossible(nil) && cutting.estimatedBytes(of: nil) == nil)
            cutting.choose(.fitting)
            #expect(cutting.size.mostBytes == cutting.fittingBytes.last)
            #expect(cutting.isPossible(nil))
            cutting.choose(.original)
            #expect(cutting.size == .original)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func whatWasAgreedToForOneSizeIsAskedAgainForAnother() async throws {
        try await withFilm(encodes: true) { _, composer, film in
            var cutting = try await cutting(of: film, in: composer)
            cutting.choose(.fitting)
            cutting.allow(sidePx: 120)
            cutting.choose(.fitting)
            #expect(cutting.askedSize.allowedSidePx == 120)
            cutting.choose(fittingBytes: 1_000)
            #expect(cutting.size.allowedSidePx == nil && cutting.size.mostBytes == 1_000)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aCopyOfTheChoicesDoesNotChangeAlong() async throws {
        try await withFilm(encodes: true) { _, composer, film in
            let found = try await cutting(of: film, in: composer)
            var tried = found
            tried.choose(.fitting)
            tried.lowerFrameRate(true)
            #expect(found.size == .original && found.outcome(nil) != tried.outcome(nil))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aSmallerFilmSaysHowLargeItIsAndIsSentLikeThat() async throws {
        try await withFilm(encodes: true, written: 1) { _, composer, film in
            try await change(film, in: composer) { $0.choose(.smaller) }
            #expect(film.options.isPreparedAhead && film.options.isCut)
            try await eventually { film.preparation?.file != nil }
            let file = try #require(film.preparation?.file)
            #expect(file.sizeBytes == smallBytes && file.isSmaller && file.whyNotSmaller == nil)
            #expect(film.countedBytes == smallBytes)
            let sent = try #require(await composer.sentFiles(in: composer.session).first)
            #expect(sent.sizeBytes == Int64(smallBytes))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFilmThatDoesNotGetSmallerGoesAsItIsAndSaysWhy() async throws {
        try await withFilm(encodes: true) { _, composer, film in
            try await change(film, in: composer) { $0.choose(.smaller) }
            try await eventually { film.preparation?.file != nil }
            let file = try #require(film.preparation?.file)
            #expect(file.sizeBytes == wholeBytes && !file.isSmaller)
            #expect(file.whyNotSmaller == .failed)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func theSizeIsStoredWithTheDraft() async throws {
        try await withFilm(encodes: true, written: 1) { proof, composer, film in
            try await change(film, in: composer) { $0.choose(.smaller) }
            await composer.saveNow()
            let later = try proof.composer(composer.session)
            await later.load()
            #expect(later.draft.attachments.first?.options.size == film.options.size)
            #expect(later.draft.attachments.first?.preparation != nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func newVideosAreMadeSmallerWhenTheSettingsSaySo() async throws {
        let name = "FilmSizeTests." + UUID().uuidString
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let settings = DeviceSettings(store: store)
        settings.compactsVideos = .smallerFile
        #expect(DeviceSettings(store: store).compactsVideos == .smallerFile)
        try await withFilm(encodes: true, written: 1, settings: settings) {
            _, composer, film in
            #expect(film.options.size.way == .smaller)
            try await eventually { film.preparation?.file?.sizeBytes == smallBytes }
            let photo = try await composer.attached("oven.png", .png)
            #expect(photo.options.size == .original)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aVideoOverTheLimitWaitsForItsCutOrSize() async throws {
        try await withFilm(encodes: true, written: 1) { _, composer, film in
            composer.remove(film)
            let large = try await composer.attached("party.mp4", .oversizedVideo)
            #expect(large.isOversized && large.needsChange)
            composer.send()
            #expect(composer.problem == .oversized && !composer.isSending)

            try await change(large, in: composer) { $0.choose(.smaller) }
            #expect(!large.needsChange)
            let sent = try #require(await composer.sentFiles(in: composer.session).first)
            #expect(sent.sizeBytes == Int64(smallBytes))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aPageOpenedAgainShowsTheSizeThatWasSavedLast() async throws {
        try await withFilm(encodes: true) { _, composer, film in
            let found = try await cutting(of: film, in: composer)
            var changed = found
            changed.choose(.fitting)
            var options = film.options
            options.size = changed.askedSize
            #expect(found.with(options).size.way == .fitting && found.size == .original)
        }
    }
}
