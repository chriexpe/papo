//! What every screen shares while the SDK's client is open: the saved accounts, the open ones, the
//! server that shows, and where the user is.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class AppModel {
    let client: FfiClient
    /// Whether this build has a key for GIPHY.
    let searchesGifs: Bool
    let accounts: Accounts
    let open: OpenAccounts
    let direct = DirectList()
    let shown: ShownServer
    let badges = ServerBadges()
    let outcomes = Outcomes()
    let settings: DeviceSettings
    let links = LinkTrust()
    let search: PlaceSearch
    let navigation: Navigation
    let pictures = Pictures()
    let video = PlayingVideo()
    let provider = ProviderPlayer()
    let sound = SoundPlayer()
    let sharing = FileSharing()
    let call: RunningCall
    let callPictures = CallPictures()
    let backdrops: CameraBackdrops
    private let callSession = CallSession()
    let screenSharing: ScreenSharing
    /// How loud everybody is in a call, for this iPhone.
    let volumes: CallVolumes
    let voice: VoiceRecorder
    private let recordingSession = RecordingSession()
    /// What the engine does with the microphone on this iPhone.
    @ObservationIgnored private(set) lazy var audioSupport = client.audioSupport()
    let talkButton = TalkButtonPlace()
    /// What the recovery page opens with, until it takes it.
    var recoveryRequest: RecoveryRequest?

    /// The app went to the background since it was last in front. Control Center only covers it.
    @ObservationIgnored private(set) var wasAway = false
    /// Says what the person could not see happen while they were away, once they are back.
    @ObservationIgnored var tellOnReturn: (() -> Void)?

    init(client: FfiClient, settings: DeviceSettings, searchesGifs: Bool) {
        self.client = client
        self.settings = settings
        self.searchesGifs = searchesGifs
        accounts = Accounts(client: client)
        open = OpenAccounts(settings: settings)
        shown = ShownServer(client: client, accounts: accounts)
        search = PlaceSearch(
            accounts: accounts, open: open, direct: direct, shown: shown, language: .shown)
        navigation = Navigation(search: search)
        call = RunningCall(client: client, device: callSession)
        screenSharing = ScreenSharing(client: client, capture: screenCapture())
        volumes = CallVolumes(client: client)
        backdrops = CameraBackdrops(client: client)
        callSession.call = call
        voice = VoiceRecorder(device: recordingSession, isInCall: { [call] in call.isUnderway })
        recordingSession.recorder = voice
        provider.leadsOut = { [weak self] page in self?.openLink(page, of: nil) }
    }

    /// The account that Chats shows; nil while it restores and when it has to sign in.
    var shownAccount: OpenAccount? {
        shown.account.flatMap { open[$0.id] }
    }

    /// What a call is joined with.
    var callSettings: FfiCallSettings { settings.voice.call }

    /// What was started in a conversation ends with it. `EndingMedia` says when.
    func closeMedia() {
        video.close()
        provider.close()
        sound.close()
        sound.files.removeAll()
        sharing.cancel()
    }

    /// The app came to the front, was covered or was left.
    func entered(_ phase: ScenePhase) {
        switch phase {
        // A connection may have died while the app was suspended.
        case .active:
            open.attendance.returned()
            accounts.reconnectAll()
            if wasAway { Task { await activity.reload() } }
            wasAway = false
            tellOnReturn?()
            tellOnReturn = nil
        case .background:
            wasAway = true
            open.attendance.left()
            provider.pause()
            voice.leave()
            BackgroundTime.finish { [open, voice] in
                await voice.ended()
                await open.saveDrafts()
                await open.finishSending()
            }
        default: break
        }
    }

    /// Follows the client for as long as the app runs.
    func follow() async {
        async let accounts: Void = keepFollowing { try await self.accounts.follow() }
        async let badges: Void = keepFollowing { try await self.badges.follow(self.client) }
        async let open: Void = open.follow(self.accounts)
        async let direct: Void = direct.follow(self.accounts)
        async let shown: Void = shown.restore()
        async let search: Void = search.follow()
        async let call: Void = keepFollowing { try await self.call.follow() }
        async let volumes: Void = keepFollowing { try await self.volumes.follow() }
        async let callNotices: Void = keepFollowing { try await self.followCallNotices() }
        async let voicePrefs: Void = self.call.follow(self.settings)
        async let videoSpace: Void = followVideoSpace()
        async let backdrops: Void = followBackdrops()
        async let callActivity: Void = followCallActivity()
        // The app may have ended in the middle of a sign-out.
        async let leaving: Void? = try? client.finishLeaving()
        _ = await (accounts, badges, open, direct, shown, search, call, videoSpace, leaving)
        _ = await (volumes, callNotices, voicePrefs, callActivity, backdrops)
    }

    /// Gives the videos that were played the room that the person chose, now and whenever it changes.
    private func followVideoSpace() async {
        for await space in Observations({ self.settings.videoSpace }) {
            // It counts from then on, also when the videos that are too many cannot be deleted now.
            try? await client.setVideoSpace(bytes: space.bytes)
        }
    }

    private func followBackdrops() async {
        guard backdrops.isAvailable else { return }
        await keepFollowing { try await self.backdrops.follow() }
    }

    /// Starts again from what is known then when following fails.
    func keepFollowing(_ follow: () async throws -> Void) async {
        while !Task.isCancelled, !client.isClosed() {
            try? await follow()
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}
