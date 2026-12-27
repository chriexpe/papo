//! The SDK's own server, run inside the tests at an address where the app can sign in. What it
//! holds and how it answers is the SDK's.

import Foundation
import PapoFFI

/// A server with one account and two channels that hold messages. It runs until `shutDown`.
final class LoopbackServer: Sendable {
    static let username = "boundary-proof"
    static let password = "Aabcdefghijklmnop!"
    /// What the person is called whom `introducePeople` introduces.
    static let introduced = "Lia Moreau"
    /// Who wrote the messages of the channels.
    static let author = "member-00000"
    /// The third channel, which holds no messages at first. The others do, and nobody has read them.
    static let emptyChannel = "boundary-channel-0002"
    /// How the first message begins that `receiveDirectMessages` leaves in the first of the list.
    static let firstDirectMessage = "Message 1000001:"

    /// What the notifications say that `notify` leaves.
    enum Notice {
        /// Comes last, and only when `notify` is asked for it.
        static let late = "Supper is on the table"
        /// Names the account. A message further up in the first channel says the same.
        static let mention = "The dough has risen"
        static let direct = "I saved you a slice"
        /// Was read already.
        static let read = "Thanks for the recipe"
    }

    let address: String
    /// Of another server beside it, which the app can add and where nobody can sign in.
    let otherAddress: String
    /// How the newest message of its first channel begins.
    let newestMessage: String

    let proof: FfiProductionProof

    /// Blocks until the server answers.
    init() throws {
        let messages: UInt32 = 80
        proof = try FfiProductionProof.open(
            directory: FileManager.default.temporaryDirectory.path,
            config: FfiProofConfig(messagesPerChannel: messages, members: 8, channels: 3),
            store: NoSecrets())
        let saved = try proof.client().observeServers().snapshot().servers
        guard let port = saved.first.flatMap({ URLComponents(string: $0.address)?.port }),
            let other = saved.dropFirst().first
        else { throw LoopbackServerError.noAddress }
        address = "http://127.0.0.1:\(try Door.open(to: UInt16(port)))"
        otherAddress = other.address
        newestMessage = "Message \(messages - 1):"
    }

    /// Two others write to the account, one of them a few messages and last, so that this
    /// conversation is the first of the list.
    func receiveDirectMessages() async throws {
        _ = try await proof.setDirectConversations(server: .primary, members: [1, 2])
        _ = try await proof.publishDirectMessages(server: .primary, member: 2, count: 1)
        _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 3)
    }

    /// Makes the account the owner of the server. The app hears of it when it signs in.
    func makeOwner() async throws {
        try await proof.makeAccountOwner(server: .primary)
    }

    /// Does not take the next change of the second role that `introducePeople` makes.
    func refuseNextChangeOfBakers() async throws {
        try await proof.failNextRoleStep(
            server: .primary, step: .change(roleId: "64000000-0000-4000-8000-000000000001"),
            status: 503)
    }

    /// Gives the server an emoji of its own, a GIF. The app hears of it when it signs in.
    func addEmoji(_ gif: Data, named name: String) async throws {
        try await proof.setEmojis(
            server: .primary, emojis: [FfiProofEmoji(name: name, format: "gif", image: gif)])
    }

    /// Refuses to tell about the conversation that is the first of the list, once, as after its
    /// person blocked the account.
    func refuseDirectConversation() async throws {
        try await proof.refuseNextDirectLookup(server: .primary, member: 1)
    }

    /// Somebody writes the first message of the third channel.
    func receiveMessageElsewhere() async throws {
        _ = try await proof.publishMessages(server: .primary, channel: 2, count: 1)
    }

    /// Every search finds the first messages that `author` now writes in the first channel, and enough
    /// follow to push them off the screen. Gives how the one begins that stands first in the results.
    /// The one after it is a picture without words.
    func leaveSomethingToFind() async throws -> String {
        let older = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
        let picture = try await proof.publishPictures(
            server: .primary, channel: 0, pictures: [.drawn(1, .systemTeal)])
        let newest = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
        try await proof.findMessages(
            server: .primary, channel: 0, messageIds: older + [picture] + newest)
        _ = try await proof.publishMessages(server: .primary, channel: 0, count: 10)
        return try Self.beginning(ofMessage: newest.last)
    }

    func lastSearch() async throws -> FfiProofSearchRequest? {
        try await proof.takeSearchRequests(server: .primary).last
    }

    /// Another member sends these in one message without words, now the newest of the first channel.
    func receivePictures(_ pictures: [FfiProofPicture]) async throws {
        _ = try await proof.publishPictures(server: .primary, channel: 0, pictures: pictures)
    }

    /// Another member sends a video of fifteen seconds, which counts them.
    func receiveVideo() async throws {
        _ = try await proof.publishVideo(server: .primary, channel: 0)
    }

    /// Others write this many messages in the first channel. Gives how the newest begins.
    func receiveMessages(_ count: UInt32) async throws -> String {
        try await receiveSeveral(count).newest
    }

    /// As `receiveMessages`, and gives how the oldest of them begins too.
    func receiveSeveral(_ count: UInt32) async throws -> (oldest: String, newest: String) {
        let messages = try await proof.publishMessages(server: .primary, channel: 0, count: count)
        return (
            try Self.beginning(ofMessage: messages.first),
            try Self.beginning(ofMessage: messages.last)
        )
    }

    /// How the message with this ID begins, which ends with the number that the message says.
    private static func beginning(ofMessage id: String?) throws -> String {
        guard let number = id.flatMap({ UInt64($0.suffix(12), radix: 16) }) else {
            throw LoopbackServerError.noNumber
        }
        return "Message \(number):"
    }

    /// Another member sends two sounds of twelve seconds in one message, a song as an M4A and one that
    /// Papo recorded, which is Ogg Opus.
    func receiveSounds() async throws {
        _ = try await proof.publishSounds(server: .primary, channel: 0)
    }

    /// Another member sends the link of a page of this kind, with its card. A post shows all
    /// `pictures`, any other page the first one.
    func receiveLink(to page: FfiProofLinkCard, pictures: [FfiProofPicture] = []) async throws {
        _ = try await proof.publishLinkCard(
            server: .primary, channel: 0, card: page, pictures: pictures,
            face: FfiProofPicture.drawn(0, .systemBlue).bytes)
    }

    /// Somebody writes in the first channel, and two others react to that. Gives how the message
    /// begins. From then on the server keeps reactions, the account's too.
    func receiveMessage(reactedWith glyph: String) async throws -> String {
        try await proof.keepReactions(server: .primary)
        let messages = try await proof.publishMessages(server: .primary, channel: 0, count: 1)
        for member: UInt32 in [1, 2] {
            try await proof.react(
                server: .primary, member: member, messageId: messages[0],
                emoji: .unicode(glyph: glyph), add: true)
        }
        return try Self.beginning(ofMessage: messages[0])
    }

    /// Lets the account pin messages. Somebody pinned one of the first in the first channel already.
    /// Gives how that one begins.
    func keepPins() async throws -> String {
        let early = 4
        try await proof.letAccountPin(server: .primary)
        let messages = try proof.messageIds(server: .primary, channel: 0)
        try await proof.setPinned(server: .primary, messageId: messages[early], isPinned: true)
        return "Message \(early):"
    }

    /// Somebody begins to type in the first channel, or stops.
    func setTyping(_ isTyping: Bool) async throws {
        try await proof.setTyping(server: .primary, channel: 0, member: 1, isTyping: isTyping)
    }

    /// Gives some of the others a presence, and the first of those who write directly a profile with
    /// everything in it. The newest message of the first channel begins with that person's name.
    func introducePeople() async throws {
        try await proof.setRoles(server: .primary, names: ["Night kitchen", "Bakers"])
        try await proof.setMemberProfile(
            server: .primary, member: 1,
            profile: FfiProofProfile(
                nickname: Self.introduced, description: "Bread first, then everything else.",
                roles: [0, 1], hasBanner: true))
        for (member, presence, status) in [
            (1, .away, "Back at four"), (2, .available, nil), (3, .busy, nil),
        ] as [(UInt32, FfiPresenceMark, String?)] {
            try await proof.setPresence(
                server: .primary, member: member, presence: presence, statusMessage: status)
        }
        guard let newest = try proof.messageIds(server: .primary, channel: 0).last else { return }
        // The proof numbers its people from here on.
        let person = "40000000-0000-4000-8000-000000000001"
        try await proof.editMessage(
            server: .primary, id: newest,
            content: "@mention(<@\(person)>) has the oven until four.")
    }

    /// From now on everybody hears of what the account changes about itself, as from the backend.
    func tellOfOwnChanges() async throws {
        try await proof.announceProfiles(server: .primary)
    }

    /// Does not take the next name or text that the account gives itself.
    func refuseNextProfileText() async throws {
        try await proof.failNextProfileChange(server: .primary, part: .words, status: 503)
    }

    /// Leaves the account notifications of today and one of long ago, whose channel is gone. The app
    /// hears of them only when it asks.
    func notify(alsoLate: Bool = false) async throws {
        let direct = try await proof.setDirectConversations(server: .primary, members: [1, 2])
        let channel = proof.channelIds(server: .primary)[0]
        // The newest page of the channel has it, and its end leaves no room for it.
        let mention = try proof.messageIds(server: .primary, channel: 0)[60]
        try await proof.editMessage(
            server: .primary, id: mention, content: Notice.mention + ", come and see!")
        let now = Int64(Date.now.timeIntervalSince1970)
        func notice(
            _ content: String, in channelId: String, by member: UInt32? = nil, minutesAgo: Int64,
            of messageId: String? = nil, isRead: Bool = false
        ) -> FfiProofNotification {
            FfiProofNotification(
                channelId: channelId, messageId: messageId, member: member,
                mentionsAccount: messageId != nil, content: content, isRead: isRead,
                createdAtUs: (now - minutesAgo * 60) * 1_000_000)
        }
        var notices = [
            notice(Notice.mention, in: channel, by: 3, minutesAgo: 4, of: mention),
            notice(Notice.direct, in: direct[0], by: 1, minutesAgo: 9),
            notice(Notice.read, in: direct[1], by: 2, minutesAgo: 12, isRead: true),
            notice(
                "", in: "99999999-9999-4999-8999-999999999999", minutesAgo: 9 * 24 * 60,
                isRead: true),
        ]
        if alsoLate { notices.append(notice(Notice.late, in: channel, by: 4, minutesAgo: 1)) }
        try await proof.setNotifications(server: .primary, notifications: notices)
    }

    func shutDown() throws {
        try proof.shutdown()
    }
}

private enum LoopbackServerError: Error {
    case noAddress
    case noNumber
    case noDoor
}

/// The proof comes with a client of its own, which nobody signs in with here.
private final class NoSecrets: FfiSecretStore {
    func read(key: FfiSecretKey) async throws -> FfiSecretRead {
        FfiSecretRead(value: nil, settled: true)
    }

    func write(key: FfiSecretKey, value: SecretBytes) async throws {
        throw FfiSecretStoreError.Unavailable
    }

    func delete(key: FfiSecretKey) async throws {}
}

/// Where the app reaches the server. The server marks its session cookie `Secure`, as Papo's backend
/// does, and the SDK sends such a cookie over plain HTTP only from a client that was made for
/// proofs, which the app's is not. So the mark comes off on the way, and the rest passes as it is.
private enum Door {
    /// Gives the port, which only this Mac can reach. The door stays open as long as the process.
    static func open(to server: UInt16) throws -> UInt16 {
        // A side that hung up is found out by writing to it, which must not end the process.
        signal(SIGPIPE, SIG_IGN)
        let door = socket(AF_INET, SOCK_STREAM, 0)
        var place = sockaddr_in(loopbackPort: 0)
        guard place.lent({ bind(door, $0, $1) }) == 0, listen(door, 64) == 0,
            place.lent({ address, size in
                var size = size
                return getsockname(door, address, &size)
            }) == 0
        else { throw LoopbackServerError.noDoor }
        Thread.detachNewThread {
            while true {
                let app = accept(door, nil, nil)
                guard app >= 0 else {
                    // A caller can be gone again before it is let in, as when the app was closed.
                    if errno == ECONNABORTED || errno == EINTR { continue }
                    return
                }
                Thread.detachNewThread { carry(between: app, and: server) }
            }
        }
        return UInt16(bigEndian: place.sin_port)
    }

    /// Passes on what the two say, until one of them hangs up.
    private static func carry(between app: Int32, and serverPort: UInt16) {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        defer {
            close(app)
            close(server)
        }
        var place = sockaddr_in(loopbackPort: serverPort)
        guard place.lent({ connect(server, $0, $1) }) == 0 else { return }
        var sides = [app, server].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        while poll(&sides, nfds_t(sides.count), -1) > 0 {
            for side in sides where side.revents != 0 {
                let words = received(from: side.fd)
                let isFromApp = side.fd == app
                guard !words.isEmpty,
                    pass(isFromApp ? words : unmarked(words), to: isFromApp ? server : app)
                else { return }
            }
        }
    }

    /// The head of an answer comes in one piece and at the start of it: the server writes it at
    /// once, and is asked something new only when its last answer was read to the end.
    private static func unmarked(_ answer: Data) -> Data {
        guard let headEnd = answer.firstRange(of: Data("\r\n\r\n".utf8)),
            let mark = answer[..<headEnd.lowerBound].firstRange(of: Data("; Secure".utf8))
        else { return answer }
        return answer[..<mark.lowerBound] + answer[mark.upperBound...]
    }

    /// Empty when that side hung up.
    private static func received(from side: Int32) -> Data {
        var bytes = [UInt8](repeating: 0, count: 64 * 1024)
        let count = recv(side, &bytes, bytes.count, 0)
        return Data(bytes.prefix(max(0, count)))
    }

    /// Whether all of it went.
    private static func pass(_ words: Data, to side: Int32) -> Bool {
        var rest = words[...]
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { send(side, $0.baseAddress, $0.count, 0) }
            guard count > 0 else { return false }
            rest = rest.dropFirst(count)
        }
        return true
    }
}

extension sockaddr_in {
    fileprivate init(loopbackPort port: UInt16) {
        self.init()
        sin_family = sa_family_t(AF_INET)
        sin_port = port.bigEndian
        sin_addr.s_addr = inet_addr("127.0.0.1")
    }

    /// Lends itself to a C function, which takes the address of any kind of network.
    fileprivate mutating func lent(
        _ use: (UnsafeMutablePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        withUnsafeMutablePointer(to: &self) { own in
            own.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                use(address, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }
}
