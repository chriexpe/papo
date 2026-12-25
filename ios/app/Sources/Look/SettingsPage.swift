//! The way to Papo's own page in iOS's Settings.

import SwiftUI

extension OpenURLAction {
    func openSettings() {
        if let settings = URL(string: UIApplication.openSettingsURLString) { self(settings) }
    }
}
