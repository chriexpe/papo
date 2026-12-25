//! One of the server's emoji by itself. Its square is there before the picture.

import PapoModel
import SwiftUI

struct EmojiPicture: View {
    let emojiId: String
    let side: CGFloat
    let account: OpenAccount

    @Environment(\.displayScale) private var scale

    var body: some View {
        let request = account.emojiRequest(emojiId, maxPixels: Int(side * scale))
        LoadedPicture(requests: request.map { [$0] } ?? [], account: account) { phase in
            if case .shown(let image) = phase {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.papoMuted.opacity(0.25).clipShape(.rect(cornerRadius: 5, style: .continuous))
            }
        }
        .frame(width: side, height: side)
    }
}
