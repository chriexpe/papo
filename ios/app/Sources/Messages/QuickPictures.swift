//! The most used reactions as pictures. A menu's row of emoji shows nothing else, and a picture that is
//! not there when it opens will be missing until it opens again.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class QuickPictures {
    private struct Drawn {
        let picture: UIImage
        /// What it was loaded as; nil for an emoji that every device has.
        let request: Pictures.Request?
    }

    /// Kept for as long as the conversation is open: `Pictures` may drop what was not drawn lately.
    private var drawn: [FfiReactionEmoji: Drawn] = [:]

    private static let side: CGFloat = 28

    /// What the pictures depend on.
    struct Needed: Equatable {
        let emoji: [FfiReactionEmoji]
        let requests: [Pictures.Request]
        let isOnline: Bool
    }

    func needed(by account: OpenAccount, scale: CGFloat) -> Needed {
        let emoji = account.quickReactions.emoji
        return Needed(
            emoji: emoji, requests: emoji.compactMap { request($0, of: account, scale: scale) },
            // Without a connection only a saved picture can be had.
            isOnline: account.facts.connection == .online)
    }

    /// One that takes its time, or never comes, holds up none of the others.
    func prepare(for account: OpenAccount, from pictures: Pictures, scale: CGFloat) async {
        await withTaskGroup(of: Void.self) { group in
            for emoji in account.quickReactions.emoji {
                switch emoji {
                case .unicode(let glyph):
                    guard drawn[emoji] == nil else { continue }
                    drawn[emoji] = Drawn(picture: .drawing(glyph), request: nil)
                case .custom:
                    guard let request = request(emoji, of: account, scale: scale),
                        drawn[emoji]?.request != request
                    else { continue }
                    group.addTask {
                        await self.load(emoji, as: request, from: pictures, of: account)
                    }
                }
            }
        }
    }

    private func load(
        _ emoji: FfiReactionEmoji, as request: Pictures.Request, from pictures: Pictures,
        of account: OpenAccount
    ) async {
        let picture = await pictures.picture(request, from: account.session)
        // Once cancelled, another call may have a newer one already.
        guard let picture, !Task.isCancelled else { return }
        drawn[emoji] = Drawn(picture: picture.fitted(Self.side), request: request)
    }

    /// Without those whose picture is not there yet: an empty place would say nothing.
    func reactions(of account: OpenAccount) -> [QuickReaction] {
        account.quickReactions.emoji.compactMap { emoji in
            drawn[emoji].map { drawn in
                QuickReaction(
                    emoji: emoji, name: emoji.name(for: account), picture: drawn.picture)
            }
        }
    }

    private func request(
        _ emoji: FfiReactionEmoji, of account: OpenAccount, scale: CGFloat
    ) -> Pictures.Request? {
        guard case .custom(let id) = emoji else { return nil }
        return account.emojiRequest(id, maxPixels: Int(Self.side * scale))
    }
}

extension UIImage {
    /// An emoji in its own colours, about as large as `side`.
    fileprivate static func drawing(_ glyph: String) -> UIImage {
        let attributes = [NSAttributedString.Key.font: UIFont.systemFont(ofSize: 24)]
        let glyph = glyph as NSString
        return UIGraphicsImageRenderer(size: glyph.size(withAttributes: attributes))
            .image { _ in glyph.draw(at: .zero, withAttributes: attributes) }
            .withRenderingMode(.alwaysOriginal)
    }
}
