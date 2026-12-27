//! One picture between its choice and Save: it is fetched, handed to the SDK, and then moved and
//! enlarged behind its frame. How that looks is `PictureEditor`'s.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class PictureEditing: Identifiable {
    struct Opened {
        let file: ChosenPicture
        /// The same picture for the screen, not in every detail.
        let image: UIImage
        /// Means nothing when it stays whole.
        var crop: PictureCrop
        let staysWhole: Bool
    }

    let use: PictureUse
    /// Nil until the picture is there.
    var opened: Opened?
    /// Why it cannot be opened.
    private(set) var problem: FeedbackLine?

    private let load: @Sendable () async throws -> PickedFile

    init(
        for use: PictureUse, load: @escaping @Sendable () async throws -> PickedFile
    ) {
        self.use = use
        self.load = load
    }

    /// Also for another attempt. Keeps what is open already.
    func open(in session: FfiSession) async {
        guard opened == nil else { return }
        problem = nil
        do {
            let opened = try await read(in: session)
            if !Task.isCancelled { self.opened = opened }
        } catch let reason as ChosenPictureProblem {
            problem = FeedbackLine(text: reason.words, action: reason.remedy)
        } catch {
            // A problem of the place that the picture comes from, such as iCloud without a connection.
            let reason = ChosenPictureProblem.failed
            problem = FeedbackLine(text: reason.words, action: reason.remedy)
        }
    }

    private func read(in session: FfiSession) async throws -> Opened {
        var file = try await load()
        let chosen: ChosenPicture
        do {
            chosen = try await session.choose(file)
        } catch .foreignFormat {
            file = try await Self.rewritten(file)
            chosen = try await session.choose(file)
        }
        guard let image = await Pictures.decode(file.bytes, maxPixels: Self.mostPixels) else {
            throw ChosenPictureProblem.unreadable
        }
        let crop = PictureCrop(width: chosen.width, height: chosen.height, shape: use.shape)
        return Opened(
            file: chosen, image: image, crop: crop, staysWhole: use.staysWhole(chosen))
    }

    /// The same picture in a format that the SDK can cut.
    @concurrent
    private nonisolated static func rewritten(_ file: PickedFile) async throws -> PickedFile {
        guard let picture = await Pictures.decode(file.bytes, maxPixels: mostPixels),
            let bytes = picture.jpegData(compressionQuality: 0.95)
        else { throw ChosenPictureProblem.unreadable }
        return PickedFile(name: file.name, bytes: bytes)
    }

    /// Of the longer side. The frame shows a quarter of it at the least, about one pixel for each of
    /// the screen's.
    private nonisolated static let mostPixels = 4096
}

extension ChosenPictureProblem {
    fileprivate var words: LocalizedStringResource {
        switch self {
        case .tooLarge: "This picture is too large."
        case .foreignFormat, .unreadable: "Papo can’t read this picture. Choose another one."
        case .failed: "Couldn’t open this picture."
        }
    }

    /// Nothing helps against what the file itself is.
    fileprivate var remedy: FeedbackLine.Action? {
        switch self {
        case .tooLarge, .foreignFormat, .unreadable: nil
        case .failed: .tryAgain
        }
    }
}
