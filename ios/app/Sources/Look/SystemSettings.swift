//! The way to Papo's own page in iOS's Settings, which is the one way out of Papo that is no link.

import SwiftUI

extension OpenURLAction {
    func openSettings() {
        if let settings = URL(string: UIApplication.openSettingsURLString) { self(settings) }
    }
}
