//! How Papo is doing on this iPhone: the connection of the account that the settings were opened with,
//! the media that are kept for all accounts, and which versions are at work.

import PapoFFI
import PapoModel
import SwiftUI

struct DiagnosticsPage: View {
    let account: OpenAccount

    @State private var cache: MediaCache

    init(account: OpenAccount, client: FfiClient) {
        self.account = account
        _cache = State(initialValue: MediaCache(client: client))
    }

    var body: some View {
        SettingsPage(name: SettingsPlace.diagnostics.name) {
            Section("Connection") { ConnectionRows(account: account) }
            Section("Cache") { CacheRows(cache: cache) }
            Section("About") {
                if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"]
                    as? String
                {
                    row(Setting.version.name, says: version).settingsRow(.version)
                }
                row("iOS", says: UIDevice.current.systemVersion).settingsRow()
            }
        }
        .task { await cache.measure() }
    }

    private func row(_ name: String, says value: String) -> some View {
        LabeledContent {
            Text(verbatim: value)
        } label: {
            SettingsLabel(name)
        }
    }
}

private struct ConnectionRows: View {
    let account: OpenAccount

    @Environment(AppModel.self) private var model
    @State private var delay = RoundTrip()

    var body: some View {
        SettingsLabel(state, line: line)
            .accessibilityElement(children: .combine)
            .settingsRow(.connection)
            .accessibilityIdentifier("connection")
            .task {
                await model.keepFollowing { try await delay.follow(account.session) }
            }
            // It is the answer to the button under it, where VoiceOver's cursor still is.
            .onChange(of: state) { _, state in
                AccessibilityNotification.Announcement(state).post()
            }
        Button {
            try? account.session.reconnect()
        } label: {
            SettingsLabel(.reconnect)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .settingsRow(.reconnect)
        .accessibilityIdentifier("reconnect-now")
    }

    private var state: String {
        switch account.facts.connection.trouble {
        case nil: String(localized: "Connected")
        case .reconnecting: String(localized: "Connecting…")
        case .offline: String(localized: "Not connected")
        }
    }

    private var line: String {
        let server = model.serverName(of: account.id) ?? ""
        guard let milliseconds = delay.milliseconds else { return server }
        return String(localized: "\(milliseconds) ms to \(server)")
    }
}

private struct CacheRows: View {
    let cache: MediaCache

    @State private var isAsking = false

    var body: some View {
        LabeledContent {
            if cache.isBeingMeasured {
                ProgressView().accessibilityLabel("Loading")
            } else if let bytes = cache.bytes {
                Text(Int64(clamping: bytes).formatted(.byteCount(style: .memory)))
            }
        } label: {
            SettingsLabel(.mediaCache)
        }
        .settingsRow(.mediaCache)
        .accessibilityIdentifier("media-cache")
        VStack(alignment: .leading, spacing: 6) {
            Button {
                isAsking = true
            } label: {
                HStack(spacing: 12) {
                    SettingsLabel(.clearMediaCache)
                    Spacer(minLength: 0)
                    if cache.isBeingCleared { ProgressView().accessibilityLabel("Loading") }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(cache.isBeingCleared)
            .accessibilityIdentifier("clear-media-cache")
            if cache.hasFailed {
                FeedbackLineView(line: FeedbackLine(text: "Couldn’t clear the media cache."))
            }
        }
        .settingsRow(.clearMediaCache)
        .sheet(isPresented: $isAsking) {
            Confirmation(
                question: String(localized: "Clear the cache?"),
                detail: String(localized: "Media will download again"), action: "Clear"
            ) {
                Task { await cache.clear() }
            }
        }
    }
}
