//! The files of one message: its album first, and everything else below it, each by itself.

import PapoModel
import SwiftUI

struct MessageFilesView: View {
    let row: MessageRow
    let account: OpenAccount

    var body: some View {
        let arrangement = row.arrangement
        if !arrangement.album.isEmpty {
            if row.unsentAttachments.isEmpty {
                AlbumView(
                    pictures: arrangement.album.map { .file(row.attachments[$0]) }, account: account
                )
            } else {
                UnsentAlbumView(places: arrangement.album, message: row, account: account)
            }
        }
        // Some attachments have no ID, and their order never changes.
        ForEach(arrangement.others, id: \.self) { place in
            if row.unsentAttachments.isEmpty {
                AttachmentView(attachment: row.attachments[place], account: account)
            } else {
                UnsentAttachmentView(
                    file: row.unsentAttachments[place], index: place, message: row,
                    account: account)
            }
        }
    }
}
