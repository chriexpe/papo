//! Which sounds this device is asked about: whether it plays a sound can only be told from the file, so
//! that has to come down first.

import PapoFFI

extension FfiAttachment {
    /// Whether it is a sound that is worth its download before anybody pressed Play. A larger one, or
    /// one of an unknown size, stays a file that can be opened.
    public var isSoundToAskAbout: Bool {
        guard showing == .sound, let sizeBytes else { return false }
        // An hour of a voice message, or a long song without any loss.
        return sizeBytes <= 40_000_000
    }
}
