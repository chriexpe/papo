//! The SDK's own server, run inside the tests at an address where the app can sign in. What it
//! holds and how it answers is the SDK's.

import Foundation
import PapoFFI

/// A server with one account and two channels that hold messages. It runs until `shutDown`.
final class LoopbackServer: Sendable {
    static let username = "boundary-proof"
    static let password = "Aabcdefghijklmnop!"

    let address: String
    /// How the newest message of its first channel begins.
    let newestMessage: String

    private let proof: FfiProductionProof

    /// Blocks until the server answers.
    init() throws {
        let messages: UInt32 = 80
        proof = try FfiProductionProof.open(
            directory: FileManager.default.temporaryDirectory.path,
            config: FfiProofConfig(messagesPerChannel: messages, members: 8, channels: 3),
            store: NoSecrets())
        let saved = try proof.client().observeServers().snapshot().servers
        guard let port = saved.first.flatMap({ URLComponents(string: $0.address)?.port }) else {
            throw LoopbackServerError.noAddress
        }
        address = "http://127.0.0.1:\(try Door.open(to: UInt16(port)))"
        newestMessage = "Message \(messages - 1):"
    }

    /// Two others write to the account, one of them a few messages and last, so that this
    /// conversation is the first of the list.
    func receiveDirectMessages() async throws {
        _ = try await proof.setDirectConversations(server: .primary, members: [1, 2])
        _ = try await proof.publishDirectMessages(server: .primary, member: 2, count: 1)
        _ = try await proof.publishDirectMessages(server: .primary, member: 1, count: 3)
    }

    /// Another member sends these in one message without words, now the newest of the first channel.
    func receivePictures(_ pictures: [FfiProofPicture]) async throws {
        _ = try await proof.publishPictures(server: .primary, channel: 0, pictures: pictures)
    }

    /// Another member sends a video of fifteen seconds, which counts them.
    func receiveVideo() async throws {
        _ = try await proof.publishVideo(server: .primary, channel: 0)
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
        // The SDK counts from there what comes after the messages of the start.
        return "Message 1000000:"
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

    func shutDown() throws {
        try proof.shutdown()
    }
}

private enum LoopbackServerError: Error {
    case noAddress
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
