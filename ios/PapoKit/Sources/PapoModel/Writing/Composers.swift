//! One session's composers, one per conversation, kept for as long as the session.

public import PapoFFI

@MainActor
public final class Composers {
    private let session: FfiSession
    private let settings: DeviceSettings
    private var byChannel: [String: Composer] = [:]

    init(_ session: FfiSession, settings: DeviceSettings = DeviceSettings()) {
        self.session = session
        self.settings = settings
    }

    /// The conversation's composer, which shows its stored draft as soon as it is read.
    public func composer(for channelId: String) throws -> Composer {
        if let composer = byChannel[channelId] { return composer }
        let composer = try Composer(session: session, channelId: channelId, settings: settings)
        byChannel[channelId] = composer
        Task { await composer.load() }
        return composer
    }

    /// Stores every draft that is not stored yet, before the app stops running.
    public func saveNow() async {
        for composer in byChannel.values { await composer.saveNow() }
    }
}
