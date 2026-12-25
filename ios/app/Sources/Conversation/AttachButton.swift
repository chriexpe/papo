//! The button beside the field that puts photos and videos into the message, and opens the panel
//! they are picked in.

import PapoModel
import SwiftUI

struct AttachButton: View {
    let composer: Composer

    @State private var isPicking = false

    var body: some View {
        Button {
            isPicking = composer.beginAttaching()
        } label: {
            Image("image").frame(width: 48, height: 48).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("Photos and videos")
        .accessibilityIdentifier("attach")
        .sheet(isPresented: $isPicking) {
            PhotoPanel(composer: composer)
        }
    }
}

extension View {
    /// Puts the button to the left of a field, at its last line. An edit changes no files.
    func attachButton(for composer: Composer) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if composer.edit == nil { AttachButton(composer: composer) }
            self
        }
    }
}
