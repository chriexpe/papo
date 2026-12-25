import Foundation
import Testing

@testable import PapoModel

@MainActor
@Suite struct AttachmentLimitsTests {
    @Test(.timeLimit(.minutes(1)))
    func aMessageTakesTenFiles() async throws {
        try await withComposer { _, _, composer in
            #expect(composer.attachmentRoom == 10)
            for number in 1...10 { composer.attach("\(number)") }
            #expect(composer.attachmentRoom == 0)
            #expect(composer.attachmentProblem == nil)
            composer.attach("one too many")
            #expect(composer.attachmentProblem == .tooMany)
            #expect(composer.draft.attachments.count == 10)
        }
    }

    /// A file can turn out not to come while the person is in the middle of a word.
    @Test(.timeLimit(.minutes(1)))
    func aProblemIsToldUntilTheFilesChangeOrGo() async throws {
        try await withComposer { _, _, composer in
            @MainActor func fail() async throws {
                composer.attach(name: "photo.jpeg") { throw CocoaError(.fileReadUnknown) }
                try await eventually { composer.attachmentProblem != nil }
            }
            try await fail()
            composer.editText { $0.edit(to: "look") }
            #expect(composer.attachmentProblem == .unreadable(name: "photo.jpeg"))
            composer.attach("a.jpg")
            #expect(composer.attachmentProblem == nil)

            try await fail()
            composer.remove(try #require(composer.draft.attachments.first))
            #expect(composer.attachmentProblem == nil)

            try await fail()
            composer.send()
            #expect(composer.attachmentProblem == nil)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func severalFilesThatDoNotComeAreCounted() async throws {
        try await withComposer { _, _, composer in
            for name in ["1.jpeg", "2.jpeg"] {
                composer.attach(name: name) { throw CocoaError(.fileReadUnknown) }
            }
            composer.attach(megabytes: 101)
            composer.attach("a.jpg")
            try await eventually { composer.attachmentProblem == .several(count: 3) }
            try await eventually { composer.hasItsFiles }
            #expect(composer.fileNames == ["a.jpg"])
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFullMessageSaysSoBeforeTheNextFileIsPicked() async throws {
        try await withComposer { _, _, composer in
            #expect(composer.beginAttaching())
            #expect(composer.attachmentProblem == nil)
            for number in 1...10 { composer.attach("\(number)") }
            #expect(!composer.beginAttaching())
            #expect(composer.attachmentProblem == .tooMany)
            composer.remove(composer.draft.attachments[0])
            #expect(composer.attachmentProblem == nil)
            #expect(composer.beginAttaching())
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func storedFilesGoBeforeNewOnesWhenNotAllFit() async throws {
        try await withComposer { proof, session, writer in
            writer.attach("1", "2", "3", "4", "5", "6")
            try await eventually { writer.hasItsFiles }
            await writer.saveNow()

            let composer = try proof.composer(session)
            composer.attach("7", "8", "9", "10", "11")
            await composer.load()
            #expect(composer.attachmentProblem == .tooMany)
            try await eventually { composer.hasItsFiles }
            #expect(composer.fileNames == (1...10).map(String.init))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFileOverTheLimitIsLeftOut() async throws {
        try await withComposer { _, _, composer in
            composer.attach("a.jpg")
            composer.attach(megabytes: 101)
            try await eventually { composer.attachmentProblem != nil }
            #expect(composer.attachmentProblem == .tooLarge(name: "101.mov"))
            #expect(composer.fileNames == ["a.jpg"])
        }
    }

    /// Sizes count from when they are known, so this does not wait until so much is copied.
    @Test(.timeLimit(.minutes(1)))
    func filesOverTheLimitTogetherAreLeftOut() async throws {
        try await withComposer { _, _, composer in
            composer.attach(megabytes: 60)
            try await eventually { composer.fileNames == ["60.mov"] }
            composer.attach(megabytes: 41)
            try await eventually { composer.attachmentProblem != nil }
            #expect(composer.attachmentProblem == .tooLargeTogether)
            #expect(composer.fileNames == ["60.mov"])
            composer.attach(megabytes: 40)
            try await eventually { composer.fileNames == ["60.mov", "40.mov"] }
            #expect(composer.attachmentProblem == nil)
            for file in composer.draft.attachments { composer.remove(file) }
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aFullDeviceIsNotBlamedOnTheFile() async throws {
        try await withComposer { _, _, composer in
            composer.attach(name: "film.mov") { throw CocoaError(.fileWriteOutOfSpace) }
            try await eventually { composer.attachmentProblem != nil }
            #expect(composer.attachmentProblem == .noRoom)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func aNameThatTheSdkRefusesIsMadeUsable() async throws {
        try await withComposer { _, session, composer in
            composer.attach("a/b\\c\r\n.jpg", "")
            try await eventually { composer.hasItsFiles }
            await composer.saveNow()
            #expect(try await session.storedFileNames(composer) == ["a_b_c__.jpg", "photo"])
        }
    }
}
