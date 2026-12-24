//! The app's start. Everything it shows hangs on the one SDK client that `Launch` opens.

import SwiftUI

@main
struct PapoApp: App {
    @State private var launch = Launch()

    var body: some Scene {
        WindowGroup {
            LaunchView(launch: launch)
                .tint(.papoLink)
        }
    }
}
