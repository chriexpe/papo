//! What an emoji can be called beside the server's others, as the SDK has it for every client.

import Foundation
public import PapoFFI

extension CustomEmojis {
    /// How many emoji a server keeps at most.
    public static let most = Int(emojiLimits().emojis)

    /// Whether the server takes no more.
    public var isFull: Bool { all.count >= Self.most }

    /// Nil for a name that a new emoji can have. Spaces around it do not count.
    public func problem(ofNew name: String) -> FfiEmojiNameProblem? {
        emojiNameProblem(name: name, names: all.map(\.name))
    }

    /// Those whose name has this in it, by their names. All of them for an empty text. Colons around a
    /// name do not count: people write it with them.
    public func listed(matching text: String) -> [FfiCustomEmoji] {
        let name = text.trimmingCharacters(in: .whitespaces.union([":"]))
        return all.filter { name.isEmpty || $0.name.localizedStandardContains(name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension ChosenPicture {
    /// Whether it can be an emoji as it is: an animated GIF that is no larger than servers take. Any
    /// other picture becomes a square.
    public var staysWholeAsEmoji: Bool {
        let limits = emojiLimits()
        return isAnimatedGif && byteCount <= Int(limits.unchangedGifBytes)
            && max(width, height) <= Int(limits.unchangedGifSidePx)
    }
}
