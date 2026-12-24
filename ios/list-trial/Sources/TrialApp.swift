//! A trial of the message list: does ChatLayout with SwiftUI rows keep messages in place on iOS 26
//! and 27? It measures itself, on invented messages, and shows nothing of the app.

import SwiftUI

@main
struct TrialApp: App {
    @State private var trial = Trial()

    var body: some Scene {
        WindowGroup {
            StartPage().environment(trial)
        }
    }
}

/// The page that the list's page is pushed from.
private struct StartPage: View {
    @Environment(Trial.self) private var trial

    var body: some View {
        @Bindable var trial = trial
        NavigationStack {
            Button("Open") { trial.open() }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(isPresented: $trial.isOpen) { TrialScreen() }
        }
    }
}
