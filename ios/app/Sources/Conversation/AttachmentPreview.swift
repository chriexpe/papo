//! How a file of the message being written is drawn in its tile: a picture, the first picture of a film,
//! or a sound as its waveform. Finding out takes a moment; `AttachmentFace` waits for it.

import AVFoundation
import PapoFFI
import PapoModel
import SwiftUI

enum AttachmentPreview {
    case picture(UIImage)
    case film(UIImage, lengthSeconds: Double?)
    /// Without a waveform for one that is too long to be decoded for it.
    case sound(FfiWaveform?, lengthSeconds: Double)

    /// Nil for a file of any other kind, and for one that this iPhone cannot read. `maxPixels` is the
    /// longer side's.
    init?(of file: DraftAttachment, in composer: Composer, maxPixels: Int) async {
        let preview: Self? =
            switch file.kindByName {
            case .video: await Self.film(file, in: composer, maxPixels: maxPixels)
            case .audio: await Self.sound(file, in: composer)
            // A picture can have any name.
            case .image, .gif, .file:
                await Pictures.decode(composer.pictureData(of: file), maxPixels: maxPixels)
                    .map(Self.picture)
            }
        guard let preview else { return nil }
        self = preview
    }

    private static func film(
        _ file: DraftAttachment, in composer: Composer, maxPixels: Int
    ) async -> Self? {
        guard let film = composer.film(of: file) else { return nil }
        let stream = StreamedAsset(film, type: .video(fileName: file.name))
        let length = try? await stream.asset.load(.duration)
        // Closes the stream.
        guard let picture = await stream.firstPicture(maxPixels: maxPixels) else { return nil }
        return .film(picture, lengthSeconds: length.flatMap { $0.isNumeric ? $0.seconds : nil })
    }

    private static func sound(_ file: DraftAttachment, in composer: Composer) async -> Self? {
        guard let copy = await composer.soundFile(of: file, in: .temporaryDirectory) else {
            return nil
        }
        // Takes the copy away again.
        let sound = SoundFile(copy)
        guard let length = await sound.lengthSeconds() else { return nil }
        let isDrawn = WaveformSketch.isDrawn(lengthSeconds: length)
        return .sound(
            isDrawn ? try? await sound.waveform(lengthSeconds: length) : nil, lengthSeconds: length)
    }
}
