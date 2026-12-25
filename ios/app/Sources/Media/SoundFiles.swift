//! The sounds that rows show: which of them this iPhone plays, what they look like, and their files for
//! as long as those are worth keeping. `SoundPlayer` plays them.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class SoundFiles {
    /// What this iPhone said about one.
    enum Answer: Equatable {
        case plays(lengthSeconds: Double)
        case refused
    }

    /// Nothing for one that was not asked about yet. Kept for as long as the app runs, so that a row
    /// that is shown again is as high as before from the start.
    private(set) var answers: [AttachmentID: Answer] = [:]

    /// Finished drawings; the SDK decides how many.
    @ObservationIgnored private let waveforms = FfiWaveformCache()
    /// The ones used last are at the end. Whoever still needs one that goes from here holds it.
    @ObservationIgnored private var files: [(id: AttachmentID, file: SoundFile)] = []
    @ObservationIgnored private var loading: [AttachmentID: Task<SoundFile, any Error>] = [:]

    /// Enough for the sounds on the screen and the one that plays.
    private static let mostFiles = 8

    /// Finds out whether this iPhone plays the sound, for which its file has to come. One that does
    /// not come is no answer, and is asked for again.
    func ask(about sound: FfiAttachment, of account: OpenAccount) async {
        guard let id = AttachmentID(sound, of: account), answers[id] == nil,
            let file = try? await file(of: sound, account: account)
        else { return }
        let length = await file.lengthSeconds()
        // Whoever called it off may also have cut iOS short, which then says nothing.
        guard !Task.isCancelled else { return }
        answers[id] = length.map(Answer.plays) ?? .refused
    }

    /// iOS said that it plays this one, and then did not.
    func refuse(_ id: AttachmentID) { answers[id] = .refused }

    /// Nil for a sound that is too long to be drawn, and when it cannot be had now.
    func waveform(
        of sound: FfiAttachment, lengthSeconds: Double, account: OpenAccount
    ) async -> FfiWaveform? {
        guard let id = AttachmentID(sound, of: account) else { return nil }
        if let known = try? waveforms.get(account: id.account, attachmentId: id.attachment) {
            return known
        }
        guard WaveformSketch.isDrawn(lengthSeconds: lengthSeconds),
            let file = try? await file(of: sound, account: account),
            let waveform = try? await file.waveform(lengthSeconds: lengthSeconds)
        else { return nil }
        try? waveforms.insert(
            account: id.account, attachmentId: id.attachment, waveform: waveform)
        return waveform
    }

    /// From this device, or else from the server. All who ask for the same one share the download,
    /// which goes on when a row scrolls away.
    func file(of sound: FfiAttachment, account: OpenAccount) async throws -> SoundFile {
        guard let id = AttachmentID(sound, of: account) else {
            throw AttachmentFileError.failed(.gone)
        }
        if let index = files.firstIndex(where: { $0.id == id }) {
            let known = files.remove(at: index)
            files.append(known)
            return known.file
        }
        if let task = loading[id] { return try await task.value }
        let task = Task { [session = account.session] in
            SoundFile(
                try await session.attachmentFile(
                    id: id.attachment, name: sound.originalFileName ?? "", in: .temporaryDirectory))
        }
        loading[id] = task
        defer { if loading[id] == task { loading[id] = nil } }
        let file = try await task.value
        files.append((id, file))
        if files.count > Self.mostFiles { files.removeFirst() }
        return file
    }

    /// Nobody looks at them any more.
    func removeAll() {
        for task in loading.values { task.cancel() }
        (loading, files) = ([:], [])
    }
}
