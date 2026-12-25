//! Opening the SDK's client on this device's profile, and what shows until it is open.

import Foundation
import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class Launch {
    enum State {
        case opening
        case open(AppModel)
        case failed
    }

    let settings = DeviceSettings()
    private(set) var state = State.opening

    /// A recovery link that opened the app, until the client is open.
    private var recoveryLink: String?

    init() {
        Look.drawn.draw(settings.appearance)
        Look.drawn.draw(settings.messages)
    }

    /// Nil until the client is open.
    var model: AppModel? {
        if case .open(let model) = state { model } else { nil }
    }

    /// iOS opens the app with a link of its own kind, which is one that sets a new password.
    func opened(_ link: URL) {
        if let model {
            UIViewController.closeAllOverPages()
            model.recover(link: link.absoluteString)
        } else {
            recoveryLink = link.absoluteString
        }
    }

    /// Does nothing once it is open: one profile takes one client.
    func open() async {
        if case .open = state { return }
        state = .opening
        do {
            var config = ffiClientConfig(dataRoot: try Self.profile().path)
            // The SDK counts what is unread only in histories it holds in memory. The default of
            // four would leave most conversations without a number; the limit in bytes stays.
            config.idleHistoryChannels = 64
            config.giphyApiKey = giphyKey(
                Bundle.main.object(forInfoDictionaryKey: "giphyApiKey") as? String)
            let searchesGifs = config.giphyApiKey != nil
            let client = try await FfiClient.opened { [config] in
                guard let services = FfiNativeServices.linked() else {
                    return try FfiClient.open(config: config, store: KeychainStore())
                }
                return try FfiClient.openWithNative(
                    config: config, store: KeychainStore(), services: services)
            }
            let model = AppModel(
                client: client, settings: settings, searchesGifs: searchesGifs)
            state = .open(model)
            if let link = recoveryLink { model.recover(link: link) }
            recoveryLink = nil
            // For as long as the app runs, and in no view's task: a file or a video that fills the
            // screen takes every view out of the window, and SwiftUI ends their tasks then. Each open
            // account would go with that, and the conversation on the page with its account.
            Task { await model.follow() }
        } catch {
            state = .failed
        }
    }

    /// The SDK's private folder. A backup leaves it out: it holds what the servers have too, and
    /// sign-ins never leave the device, so a restored copy could not use it.
    private static func profile() throws -> URL {
        var folder = URL.applicationSupportDirectory.appending(path: "Papo")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder
    }
}

struct LaunchView: View {
    let launch: Launch

    var body: some View {
        // Not a `Group`: that would hand the task to each branch, and one that failed would try again
        // without end.
        ZStack {
            switch launch.state {
            case .opening:
                ScreenGround.sidebar.ignoresSafeArea()
            case .open(let model):
                RootView().environment(model)
            case .failed:
                Notice("Papo couldn’t open its data on this device.") {
                    Button("Retry") { Task { await launch.open() } }
                }
                .screenGround(.sidebar)
            }
        }
        .tint(.papoLink)
        .onChange(of: launch.settings.appearance) { _, chosen in Look.drawn.draw(chosen) }
        .onChange(of: launch.settings.appearance.theme?.isDark, initial: true) { _, isDark in
            LightOrDark.apply(isDark: isDark)
        }
        .onChange(of: launch.settings.messages) { _, chosen in Look.drawn.draw(chosen) }
        .onChange(of: launch.settings.textSizeSteps, initial: true) { _, steps in
            TextSize.apply(steps: steps)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)
        ) { _ in TextSize.apply(steps: launch.settings.textSizeSteps) }
        .task { await launch.open() }
    }
}
