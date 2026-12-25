//! The app's start. Everything it shows hangs on the one SDK client that `Launch` opens.

import SwiftUI

@main
struct PapoApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase
    @State private var launch = Launch()

    var body: some Scene {
        WindowGroup {
            LaunchView(launch: launch)
                .tint(.papoLink)
                .onOpenURL { launch.opened($0) }
        }
        // Not in a view: none of them is in the window while a file or a video fills the screen.
        .onChange(of: phase) { _, phase in launch.model?.entered(phase) }
    }
}
