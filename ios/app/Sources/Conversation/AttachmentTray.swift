//! The files of the message being written, in a row over the field that scrolls sideways.

import PapoModel
import SwiftUI

struct AttachmentTray: View {
    let composer: Composer

    /// Whose options are open.
    @State private var chosen: DraftAttachment?

    private var corner: CGFloat { composer.draft.reply == nil ? 24 : 0 }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(composer.draft.attachments) { file in
                    AttachmentTile(file: file, composer: composer) { chosen = file }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
        }
        .scrollIndicators(.hidden)
        // Tiles that scroll past the field's round corners would stick out of the glass. Under the
        // line of a reply the tray has none.
        .clipShape(.rect(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous))
        .sheet(item: $chosen) { file in
            AttachmentOptionsPanel(file: file, composer: composer)
        }
    }
}
