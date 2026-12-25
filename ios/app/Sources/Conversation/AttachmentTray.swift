//! The files of the message being written, in a row over the field that scrolls sideways.

import PapoModel
import SwiftUI

struct AttachmentTray: View {
    let composer: Composer

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(composer.draft.attachments) { file in
                    AttachmentTile(file: file, composer: composer)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
        }
        .scrollIndicators(.hidden)
        // Tiles that scroll past the field's round corners would stick out of the glass.
        .clipShape(.rect(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous))
    }
}
