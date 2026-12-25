//! How a picture beside a name and the names in a message’s text lead to someone’s profile. The name
//! above a message does so in `MessageHeading`.

import PapoModel
import SwiftUI

extension View {
    /// Makes a picture a button that leads to its person. Without one, or with nobody to `open` them,
    /// it stays a picture.
    ///
    /// VoiceOver does not hear of it: the name beside the picture does the same.
    @ViewBuilder func leading(
        to userId: String?, open: ((_ userId: String) -> Void)?
    ) -> some View {
        if let userId, let open {
            Button {
                open(userId)
            } label: {
                contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        } else {
            self
        }
    }

    /// Opens the people named in the text inside, and hands every other link to `openLink`.
    func peopleInText(
        open: ((_ userId: String) -> Void)?, openLink: @escaping (_ link: URL) -> Void
    ) -> some View {
        environment(
            \.openURL,
            OpenURLAction { url in
                if let userId = PersonLink.userId(in: url) { open?(userId) } else { openLink(url) }
                return .handled
            })
    }
}
