//! What a search finds by name, while it is still typed: channels, people and direct conversations.
//! Nothing is asked of a server for it. Who counts and what matches is the SDK's to say, except for
//! voice channels, which it does not look at.

import Foundation
public import Observation
public import PapoFFI

@MainActor
@Observable
public final class FoundNames {
    /// Somebody, with the way to the conversation with them if there is one.
    public struct Person: Hashable, Identifiable, Sendable {
        public let account: FfiAccountId
        public let userId: String
        public let name: String
        public let username: String?
        /// Of the direct conversation with them. Nil when there is none yet.
        public let channelId: String?

        /// The same person is somebody else on another server.
        public var id: Self { self }
    }

    /// Of the server that Chats shows, the best match first, and voice channels after the others.
    public private(set) var channels: [FfiChannelItem] = []
    /// Those with a conversation first, on any server. The others are on the one that Chats shows.
    public private(set) var people: [Person] = []
    /// Nil while no names are looked for.
    private(set) var answered: NameQuestion?

    public var isEmpty: Bool { channels.isEmpty && people.isEmpty }

    /// Everything that the answer depends on.
    struct Lookup: Sendable {
        let question: NameQuestion
        /// Of the server that Chats shows. Nil while there is none.
        let shown: FfiSession?
        let channels: [FfiChannelItem]
        let members: [FfiMemberItem]
        /// The other accounts, in the order in which their conversations come.
        let others: [FfiSession]
        let conversations: [FfiDirectMessageItem]
        let blocked: [Set<String>]
    }

    /// Looks again with every change of `lookup`, until the task is cancelled. Nil looks for nothing.
    func follow(_ lookup: @escaping @MainActor @Sendable () -> Lookup?) async {
        for await lookup in Observations({ lookup() }) {
            guard let lookup else {
                (channels, people, answered) = ([], [], nil)
                continue
            }
            // A large server has thousands of people.
            let found = try? await runBlocking { (lookup.foundChannels, lookup.foundPeople) }
            guard !Task.isCancelled, let found else { return }
            (channels, people) = found
            answered = lookup.question
        }
    }
}

/// What a text asks for by name.
struct NameQuestion: Equatable, Sendable {
    let name: String
    let wantsChannels: Bool
    let wantsPeople: Bool

    /// Nil for a text that is only about messages, as one with a filter is.
    init?(_ text: SearchText) {
        let typed = text.typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.filters.isEmpty, !typed.isEmpty, !typed.contains(":") else { return nil }
        wantsChannels = !typed.hasPrefix("@")
        wantsPeople = !typed.hasPrefix("#")
        name =
            wantsChannels && wantsPeople
            ? typed : typed.dropFirst().trimmingCharacters(in: .whitespaces)
    }
}

extension SearchText {
    /// Whether it begins as the name of a channel or of a person does.
    var asksForNamesOnly: Bool {
        guard let question = NameQuestion(self) else { return false }
        return !question.wantsChannels || !question.wantsPeople
    }
}

extension FoundNames.Lookup {
    fileprivate var foundChannels: [FfiChannelItem] {
        guard question.wantsChannels, let shown else { return [] }
        let targets = jumpTargets(sessions: [shown], query: "#" + question.name)
        let text = targets.compactMap { target in
            channels.first { target.kind == .channel(channelId: $0.id) }
        }
        let voice = channels.filter { channel in
            channel.kind == .voice
                && (question.name.isEmpty
                    || channel.name?.localizedStandardContains(question.name) == true)
        }
        return text + voice
    }

    /// One session after another: the SDK finds so many for each call, and the people of a large
    /// server would leave no room for the conversations on the others.
    fileprivate var foundPeople: [FoundNames.Person] {
        guard question.wantsPeople else { return [] }
        let query = "@" + question.name
        let here = shown.map { jumpTargets(sessions: [$0], query: query) } ?? []
        let elsewhere = others.flatMap { jumpTargets(sessions: [$0], query: query) }
        let conversations = (here + elsewhere).compactMap(FoundNames.Person.init(talkingTo:))
        return conversations + here.compactMap(FoundNames.Person.init(notTalkingTo:))
    }
}

extension FoundNames.Person {
    /// Nil for a target without a conversation.
    fileprivate init?(talkingTo target: FfiJumpTarget) {
        guard case .direct(let channelId, let userId) = target.kind else { return nil }
        self.init(target, userId: userId, channelId: channelId)
    }

    /// Nil for all but a person without a conversation.
    fileprivate init?(notTalkingTo target: FfiJumpTarget) {
        guard case .person(let userId) = target.kind else { return nil }
        self.init(target, userId: userId, channelId: nil)
    }

    private init(_ target: FfiJumpTarget, userId: String, channelId: String?) {
        account = target.account
        self.userId = userId
        name = target.name
        username = target.username
        self.channelId = channelId
    }
}
