//! The pictures of the server's emoji that stand among words, each in the middle of a square. A view
//! keeps the ones that it drew: its text is put together again whenever another one arrives.

import PapoModel
import SwiftUI

struct EmojiSquares: DynamicProperty {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    @State private var drawn: [Pictures.Request: UIImage] = [:]

    /// Nil until the picture is there.
    func square(of emojiId: String, side: CGFloat, for account: OpenAccount) -> UIImage? {
        request(emojiId, side, account).flatMap { request in
            drawn[request] ?? model.pictures.decoded(request)?.fitted(side)
        }
    }

    private func request(
        _ emojiId: String, _ side: CGFloat, _ account: OpenAccount
    ) -> Pictures.Request? {
        account.emojiRequest(emojiId, maxPixels: Int(side * scale))
    }

    fileprivate struct Attempt: Equatable {
        let requests: Set<Pictures.Request>
        let isOnline: Bool
    }

    /// They are loaded again when they change, or once there is a connection.
    fileprivate func attempt(
        _ emojiIds: Set<String>, side: CGFloat, for account: OpenAccount
    ) -> Attempt {
        Attempt(
            requests: Set(emojiIds.compactMap { request($0, side, account) }),
            isOnline: account.facts.connection == .online)
    }

    fileprivate func load(_ emojiIds: Set<String>, side: CGFloat, for account: OpenAccount) async {
        await withTaskGroup(of: Void.self) { group in
            for id in emojiIds { group.addTask { await load(id, side: side, for: account) } }
        }
    }

    private func load(_ emojiId: String, side: CGFloat, for account: OpenAccount) async {
        guard let request = request(emojiId, side, account), drawn[request] == nil else { return }
        let picture = await model.pictures.picture(request, from: account.session)
        drawn[request] = picture?.fitted(side)
    }
}

extension View {
    /// Loads the pictures of these emoji into `squares` while this shows.
    func loading(
        _ emojiIds: Set<String>, into squares: EmojiSquares, side: CGFloat, for account: OpenAccount
    ) -> some View {
        task(id: squares.attempt(emojiIds, side: side, for: account)) {
            await squares.load(emojiIds, side: side, for: account)
        }
    }
}
