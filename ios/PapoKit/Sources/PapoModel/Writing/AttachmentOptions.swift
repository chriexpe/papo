//! What a person decides about a file before it is sent: its name, whether others see it covered,
//! whether what it tells besides the picture or the sound goes, which part of a picture, a sound or a film
//! is left, and how large a film may be. A value to try things out on: the file changes only when its
//! composer applies it.

import Foundation
public import PapoFFI

public struct AttachmentOptions: Equatable, Sendable {
    /// The name without its ending, as it is typed.
    public var stem: String
    /// With its dot, or empty for a file without one. What the file is goes by it, so nobody types it.
    public private(set) var ending: String
    /// Whether others see it only once they ask for it.
    public var isSpoiler = false
    /// Nil for a picture that goes as it is, and for any other file.
    public var pictureCut: PictureCut?
    /// Nil for a sound or a film that goes from its beginning to its end, and for any other file.
    public var kept: FfiTrimRange?
    /// Whether a film is encoded again so that `kept` begins right where it says.
    public var isCutExact = false
    /// How large a film goes. As it is for any other file.
    public var size = FilmSize.original
    /// Whether the place, the camera and all else that is not the picture or the sound stays here. The
    /// name goes too, since it can tell as much: the SDK sends such a file under a random one.
    public private(set) var removesMetadata = false
    /// Whether that is still to be found out: a new file whose metadata goes if it has any that can. A
    /// message that is sent meanwhile leaves it to the SDK.
    private(set) var isUndecided = false
    /// What the file was called before its metadata was to go.
    private var nameWithMetadata: String?

    init(name: String) {
        (stem, ending) = Self.parts(of: name)
    }

    init(_ stored: FfiOutgoingAttachment) {
        self.init(name: stored.filename)
        isSpoiler = stored.spoiler
        pictureCut = PictureCut(quarterTurns: stored.edit.quarterTurns, area: stored.edit.crop)
        kept = stored.edit.trim
        isCutExact = stored.edit.cut == .exact
        size = FilmSize(of: stored.edit)
        isUndecided = stored.edit.anonymize == .whereSupported
        removesMetadata = stored.edit.anonymize != .off && !isUndecided
    }

    public var name: String { stem + ending }

    /// Whether only a part of the file goes, a picture gets turned, or a film smaller.
    public var isCut: Bool { pictureCut != nil || isPreparedAhead }

    /// Whether a sound or a film is changed in a way that can take long.
    public var isPreparedAhead: Bool { kept != nil || size != .original }

    /// Leaves a sound or a film as it is.
    public mutating func keepWhole() {
        kept = nil
        isCutExact = false
        size = .original
    }

    /// Whether the file can be called so.
    public var hasName: Bool { stem.contains { !$0.isWhitespace } }

    /// Gives it a random name. Without one from the SDK, which happens only when the device has no
    /// randomness left, it stays as it is.
    public mutating func drawName(_ draw: (String) throws -> String = randomAttachmentName) {
        guard let drawn = try? draw(name) else { return }
        (stem, ending) = Self.parts(of: drawn)
    }

    /// Switches between the file as it is and only its picture or sound. The name that it had comes
    /// back with the rest.
    public mutating func removeMetadata(
        _ removes: Bool, _ draw: (String) throws -> String = randomAttachmentName
    ) {
        isUndecided = false
        guard removes != removesMetadata else { return }
        removesMetadata = removes
        if removes {
            nameWithMetadata = name
            drawName(draw)
        } else if let nameWithMetadata {
            (stem, ending) = Self.parts(of: nameWithMetadata)
            self.nameWithMetadata = nil
        }
    }

    /// Leaves it open whether the metadata goes, until somebody looked into the file.
    mutating func leaveMetadataOpen() { isUndecided = true }

    /// `edit` with these options in it.
    func applied(to edit: FfiAttachmentEdit) -> FfiAttachmentEdit {
        var edit = edit
        edit.anonymize = isUndecided ? .whereSupported : removesMetadata ? .required : .off
        // The name that is shown is the one that goes.
        edit.randomNameChosen = removesMetadata
        edit.quarterTurns = pictureCut?.quarterTurns ?? 0
        edit.crop = pictureCut?.area
        edit.trim = kept
        edit.cut = kept != nil && isCutExact ? .exact : .lossless
        size.apply(to: &edit)
        return edit
    }

    /// As the SDK takes it: a name without the characters that it refuses, along with the whole message.
    var forSending: AttachmentOptions {
        var options = self
        options.stem = stem.trimmingCharacters(in: .whitespaces).asFileName
        return options
    }

    private static func parts(of name: String) -> (stem: String, ending: String) {
        let parts = NSString(string: name)
        guard !parts.pathExtension.isEmpty else { return (name, "") }
        return (parts.deletingPathExtension, "." + parts.pathExtension)
    }
}

extension Composer {
    /// Changes what goes with the message, for a file that is there and is called something.
    public func apply(_ options: AttachmentOptions, to file: DraftAttachment) {
        guard options.hasName, options != file.options,
            draft.attachments.contains(where: { $0 === file })
        else { return }
        file.options = options.forSending
        file.prepare(in: session, attendance: attendance)
        edited()
    }

    /// Tries once more to change a sound or a film as it was asked for.
    public func prepareAgain(_ file: DraftAttachment) {
        file.dropPreparation()
        file.prepare(in: session, attendance: attendance)
        edited()
    }

    /// Whether this is a picture, a sound or a film, which tell more than they show, also when the SDK
    /// cannot take that out. Nil while the SDK cannot look into the file.
    func hasMetadata(_ file: DraftAttachment) async -> Bool? {
        guard case .ready(let staged) = file.state else { return nil }
        do {
            return switch try await session.inspectAttachment(source: staged) {
            case .image, .media: true
            case .other, .unrecognized: false
            }
        } catch let error as FfiOutgoingError where error.isAboutChanges {
            return true
        } catch {
            return nil
        }
    }

    /// Whether the SDK can take everything but the picture or the sound out of this file. It looks
    /// through all of it, so a file for which this says no is one that it would refuse to send.
    public func canRemoveMetadata(from file: DraftAttachment) async -> Bool {
        guard case .ready(let staged) = file.state else { return false }
        return switch try? await session.inspectAttachment(source: staged) {
        case .image, .media: true
        case .other, .unrecognized, nil: false
        }
    }
}

extension FfiOutgoingError {
    /// Whether a file could not be changed on its way out: its metadata taken away, or a part of it cut.
    var isAboutChanges: Bool {
        switch self {
        case .Image, .Media: true
        default: false
        }
    }
}

extension String {
    /// Without the characters that the SDK refuses in a file's name.
    var asFileName: String {
        let refused = "/\\\r\n\0".unicodeScalars
        var name = String.UnicodeScalarView()
        name.append(contentsOf: unicodeScalars.map { refused.contains($0) ? "_" : $0 })
        return String(name)
    }
}
