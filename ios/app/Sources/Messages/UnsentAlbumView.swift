//! The album of a message that the server does not have yet, drawn from this device and as large as
//! it will be. Each picture shows how far it is, and the last cell how far all the rest are.

import PapoFFI
import PapoModel
import SwiftUI

struct UnsentAlbumView: View {
    /// The pictures' places in the message, by which the SDK knows them.
    let places: [Int]
    let message: MessageRow
    let account: OpenAccount

    var body: some View {
        AlbumRoom(count: places.count) { cell, album, box in
            let file = message.unsentAttachments[places[cell]]
            let picture = ZStack {
                if file.isSpoiler {
                    UnsentCover()
                } else {
                    UnsentPicture(
                        file: file, name: file.kind.pictureName(at: cell, of: places.count),
                        index: places[cell], localId: message.id, box: box, account: account)
                }
            }
            if album.counts(in: cell) {
                picture.overlay { rest(from: cell, more: album.more) }
            } else {
                picture.overlay {
                    UploadShade(
                        name: file.name,
                        progress: account.outbox[file: places[cell], of: message.id],
                        message: message, account: account)
                }
            }
        }
    }

    @ViewBuilder private func rest(from cell: Int, more: Int) -> some View {
        let words = Text("\(more) more images")
        if message.isUnderway {
            let waiting = Array(places[cell...])
            UploadShade(
                // Together with the one in this cell.
                name: String(localized: "\(waiting.count) more images"),
                progress: account.outbox[files: waiting, of: message.id], message: message,
                account: account
            )
            .overlay(alignment: .bottomTrailing) {
                AlbumCount(more: more)
                    .padding(6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            Color.black.opacity(0.6)
            AlbumCount(more: more).accessibilityLabel(words)
        }
    }
}
