//! Which sounds this device is asked about: whether it plays a sound can only be told from the file, so
//! that has to come down first. Until then the sound has the room of a player, which most turn into.

import PapoFFI

/// An hour of a voice message, or a long song without any loss.
private let largestSoundBytes = 40_000_000

extension FfiAttachment {
    /// Whether it is a sound that is worth its download before anybody pressed Play. A larger one, or
    /// one of an unknown size, stays a file that can be opened.
    public var isSoundToAskAbout: Bool {
        guard showing == .sound, let sizeBytes else { return false }
        return sizeBytes <= largestSoundBytes
    }
}

extension UnsentAttachment {
    /// Whether it is a sound that has the room of a player once the server has it. Its row must not
    /// grow then.
    public var hasRoomOfPlayer: Bool {
        guard kind == .audio else { return false }
        // The cover of a sound is as high as a player, whatever is under it. While the SDK does not
        // know the size yet, hardly any sound is too large.
        guard !isSpoiler, let sizeBytes else { return true }
        return sizeBytes <= largestSoundBytes
    }
}
