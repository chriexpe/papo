//! What leads out of a message from its menu: its links and its videos.

import PapoFFI
import PapoModel
import SwiftUI

extension AppModel {
    /// The menu that asked has closed by then and cannot say that it did not work.
    func openLink(_ link: URL, with openURL: OpenURLAction) {
        openURL(link) { isOpened in
            guard !isOpened else { return }
            self.outcomes.report(String(localized: "Couldn’t open this link."))
        }
    }

    /// Puts them among the person's photos.
    func saveVideos(_ videos: [FfiAttachment], of account: OpenAccount) {
        outcomes.confirm(String(localized: "Saving…"))
        PictureSaving().save(videos.map(MessageMedia.file), of: account, outcomes: outcomes)
    }
}
