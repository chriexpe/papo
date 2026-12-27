//! A picture that somebody chose to stand for them, from the file to the SDK's hands.

import Foundation
public import PapoFFI

/// The SDK keeps the file as long as this is kept.
public struct ChosenPicture: Sendable {
    /// In pixels, as the picture is shown.
    public let width: Int
    public let height: Int
    let byteCount: Int
    let isAnimatedGif: Bool

    let file: FfiStagedAttachment
}

public enum ChosenPictureProblem: Error, Equatable, Sendable {
    /// A picture in a format that the SDK does not cut, such as the iPhone's own.
    case foreignFormat
    case tooLarge
    /// No picture, or a damaged one.
    case unreadable
    /// The file could not be copied, or the account signed out.
    case failed
}

extension FfiSession {
    /// Copies the file and looks into it.
    public func choose(
        _ picture: PickedFile
    ) async throws(ChosenPictureProblem) -> ChosenPicture {
        do {
            let file = try await beginAttachmentInput().copy(picture.bytes)
            let info = try await inspectImage(source: file)
            return ChosenPicture(
                width: Int(info.width), height: Int(info.height), byteCount: picture.bytes.count,
                isAnimatedGif: info.format == .gif && info.animated, file: file)
        } catch FfiOutgoingError.Image(let reason) {
            throw ChosenPictureProblem(reason)
        } catch FfiStagingError.TooLarge {
            throw .tooLarge
        } catch {
            throw .failed
        }
    }
}

extension ChosenPictureProblem {
    fileprivate init(_ reason: FfiImageError) {
        switch reason {
        case .Unsupported: self = .foreignFormat
        case .TooLarge: self = .tooLarge
        case .NotAnImage, .Malformed, .Animated, .InvalidEdit: self = .unreadable
        case .Source, .Unrecognized: self = .failed
        }
    }
}
