//! What the app holds for each account that is signed in: its server's facts, channels, people and
//! drafts, followed for as long as its session is open.

public import Observation
public import PapoFFI

/// One account's session with everything its screens read. An account that signs in again gets
/// another one.
@MainActor
@Observable
public final class OpenAccount: Identifiable {
    public nonisolated let id: FfiAccountId
    public nonisolated let session: FfiSession
    public let facts = ServerFacts()
    public let channels = ChannelList()
    public let people = People()
    public let blocks = Blocks()
    public let pictureChanges = PictureChanges()
    public let emojis = CustomEmojis()
    public let badges = ConversationBadges()
    public let mutes = ChannelMutes()
    public let inbox: Inbox
    public let replyDefault = ReplyDefault()
    public let outbox = Outbox()
    public let quickReactions = QuickReactions()
    public let favoriteGifs: FavoriteGifs
    public let ownReactions = OwnReactions()
    public let typing = Typing()
    public let rooms = VoiceRooms()
    public let ownProfile: OwnProfile
    public let rights = ServerRights()
    public let management: ServerManagement
    public let channelManagement: ChannelManagement
    public let roles: ServerRoles
    public let bans: ServerBans
    public let emojiManagement: EmojiManagement
    public let webhooks: ServerWebhooks
    public let composers: Composers

    init(
        _ session: FfiSession, settings: DeviceSettings = DeviceSettings(),
        attendance: AppAttendance = AppAttendance()
    ) {
        id = session.account()
        self.session = session
        inbox = Inbox(session)
        favoriteGifs = FavoriteGifs(session)
        composers = Composers(session, settings: settings, attendance: attendance)
        ownProfile = OwnProfile(session)
        management = ServerManagement(session)
        channelManagement = ChannelManagement(session, list: channels)
        roles = ServerRoles(session)
        bans = ServerBans(session)
        emojiManagement = EmojiManagement(session)
        webhooks = ServerWebhooks(session)
    }

    /// Follows all of it until the session closes or the task is cancelled.
    func follow() async {
        let session = session
        async let facts: Void = keepFollowing { try await self.facts.follow(session) }
        async let channels: Void = keepFollowing { try await self.channels.follow(session) }
        async let roles: Void = keepFollowing { try await self.roles.follow() }
        async let people: Void = keepFollowing { try await self.people.follow(session) }
        async let blocks: Void = keepFollowing { try await self.blocks.follow(session) }
        async let pictures: Void = keepFollowing { try await self.pictureChanges.follow(session) }
        async let emojis: Void = keepFollowing { try await self.emojis.follow(session) }
        async let badges: Void = keepFollowing { try await self.badges.follow(session) }
        async let mutes: Void = keepFollowing { try await self.mutes.follow(session) }
        async let inbox: Void = keepFollowing { try await self.inbox.follow() }
        async let replies: Void = keepFollowing { try await self.replyDefault.follow(session) }
        async let changes: Void = keepFollowing { try await session.dropOutdatedChanges() }
        async let outbox: Void = keepFollowing { try await self.outbox.follow(session) }
        async let quick: Void = keepFollowing { try await self.quickReactions.follow(session) }
        async let gifs: Void = keepFollowing { try await self.favoriteGifs.follow() }
        async let reactions: Void = keepFollowing { try await self.ownReactions.follow(session) }
        async let typing: Void = keepFollowing { try await self.typing.follow(session) }
        async let rooms: Void = keepFollowing { try await self.rooms.follow(session) }
        async let rights: Void = keepFollowing { try await self.rights.follow(session) }
        async let managing: Void = self.channelManagement.follow()
        async let ownProfile: Void = self.ownProfile.follow(self.facts.roster)
        _ = await (facts, channels, people, pictures, emojis, badges, replies, changes, outbox)
        _ = await (quick, gifs, reactions, typing, inbox, blocks, mutes, rooms, rights)
        _ = await (roles, managing, ownProfile)
    }

    fileprivate var isSending: Bool {
        switch facts.connection {
        case .online, .connecting: outbox.hasWork
        case .backoff, .offline, .unsupported: false
        }
    }

    /// Starts again from the current state when following fails: a list that stopped changing would
    /// look right and be wrong.
    func keepFollowing(_ follow: @MainActor () async throws -> Void) async {
        while !Task.isCancelled, !session.isClosed() {
            try? await follow()
            // The SDK may take a moment to close a session whose lists it has ended.
            try? await Task.sleep(for: .milliseconds(500))
        }
    }
}

/// The open accounts of every server.
@MainActor
@Observable
public final class OpenAccounts {
    private var byId: [FfiAccountId: OpenAccount] = [:]
    @ObservationIgnored private var following: [FfiAccountId: Task<Void, Never>] = [:]
    @ObservationIgnored private let settings: DeviceSettings
    /// The app tells it when the person comes and goes.
    @ObservationIgnored public let attendance = AppAttendance()

    public init(settings: DeviceSettings) {
        self.settings = settings
    }

    /// Nil while the account restores and when it has to sign in.
    public subscript(account: FfiAccountId) -> OpenAccount? { byId[account] }

    /// All of them, in the order the servers have in the app.
    func inOrder(of accounts: Accounts) -> [OpenAccount] {
        accounts.servers.flatMap { server in
            accounts.accounts.filter { $0.id.serverId == server.id }.compactMap { byId[$0.id] }
        }
    }

    /// Opens and drops accounts as their sessions come and go, until the task is cancelled.
    public func follow(_ accounts: Accounts) async {
        for await sessions in Observations({ accounts.sessions }) {
            show(sessions)
        }
        show([:])
    }

    /// Stores every draft that is not stored yet, as before the app is suspended.
    public func saveDrafts() async {
        for account in byId.values {
            await account.composers.saveNow()
        }
    }

    /// Returns once no message waits any more that could be sent now, or when the task is cancelled.
    public func finishSending() async {
        // Those that wait for their files come into an outbox only then.
        let waiting = Observations { self.byId.values.contains(where: \.composers.isSending) }
        for await isWaiting in waiting where !isWaiting { break }
        for account in byId.values { try? await account.outbox.catchUp(with: account.session) }
        let sending = Observations { self.byId.values.contains(where: \.isSending) }
        for await isSending in sending where !isSending { return }
    }

    private func show(_ sessions: [FfiAccountId: FfiSession]) {
        for (id, account) in byId where sessions[id] !== account.session {
            following.removeValue(forKey: id)?.cancel()
            byId[id] = nil
        }
        for (id, session) in sessions where byId[id] == nil {
            let account = OpenAccount(session, settings: settings, attendance: attendance)
            byId[id] = account
            following[id] = Task { await account.follow() }
        }
    }
}
