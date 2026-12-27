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
    /// longer side's, and `cut` is what is done to a picture.
    init?(
        of file: DraftAttachment, cut: PictureCut?, in composer: Composer, maxPixels: Int
    ) async {
        let preview: Self? =
            switch file.kindByName {
            case .video: await Self.film(file, in: composer, maxPixels: maxPixels)
            case .audio: await Self.sound(file, in: composer)
            // A picture can have any name.
            case .image, .gif, .file:
                await Self.picture(file, cut: cut, in: composer, maxPixels: maxPixels)
            }
        guard let preview else { return nil }
        self = preview
    }

    /// As it goes out. A part of it is drawn from a larger picture, to be as sharp as the whole.
    private static func picture(
        _ file: DraftAttachment, cut: PictureCut?, in composer: Composer, maxPixels: Int
    ) async -> Self? {
        guard let cut, let info = await composer.editablePicture(of: file)
        else {
            return await Pictures.decode(composer.pictureData(of: file), maxPixels: maxPixels)
                .map(Self.picture)
        }
        let crop = PictureCrop(width: Int(info.width), height: Int(info.height), cut: cut)
        let longerSide = Double(max(info.width, info.height))
        let share = Double(max(crop.area.width, crop.area.height)) / longerSide
        let wholePixels = min(Double(maxPixels) / share, longerSide, Double(Pictures.mostPixels))
        return await Pictures.decode(composer.pictureData(of: file), maxPixels: Int(wholePixels))
            .map { .picture($0.cut(as: crop, maxPixels: Double(maxPixels))) }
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
