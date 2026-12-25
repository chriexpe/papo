//! The key that a build of the app has for GIPHY. It is never shown, logged or stored.

import Foundation
public import PapoFFI

/// Reads a build's key. Nil where nobody gave one, and for what cannot be a key: the SDK would not open
/// the app's data with that, and only the search for GIFs is worth less than all of it.
public func giphyKey(_ given: String?) -> SecretBytes? {
    let key = (given ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let isKey =
        (1...1024).contains(key.utf8.count) && key.utf8.allSatisfy { (0x21...0x7E).contains($0) }
    // Xcode puts nothing there for a setting that is empty, but leaves the name of one it cannot read.
    return isKey && !key.hasPrefix("$(") ? SecretBytes(key.utf8) : nil
}
