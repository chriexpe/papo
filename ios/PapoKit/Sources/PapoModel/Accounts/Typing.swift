//! Who types in the conversations of an account at this moment, and what is said of them. The SDK
//! leaves out the account itself, ends typing that nothing renews, and knows of none without a
//! connection. How it looks is the screen's.

import Foundation
public import Observation
public import PapoFFI

/// The people typing in one conversation, in words that go before or into a sentence.
public enum TypingLine: Equatable, Sendable {
    /// One person with words of their own for it, which follow the name.
    case phrase(name: String, String)
    case one(name: String)
    /// Every name, in alphabetical order.
    case several(names: String)

    /// Of one person, whose words are empty when they have none.
    public init(name: String, phrase: String?) {
        if let phrase, !phrase.isEmpty {
            self = .phrase(name: name, phrase)
        } else {
            self = .one(name: name)
        }
    }
}

/// Whoever types in the conversations of one exact session. Another session gets a fresh object.
@MainActor
@Observable
public final class Typing {
    private var byChannel: [String: [FfiTypingItem]] = [:]

    public init() {}

    /// Nil when nobody types there. `nobody` stands for a person without a name.
    public func line(in channelId: String, among people: People, nobody: String) -> TypingLine? {
        guard let typing = byChannel[channelId], let first = typing.first else { return nil }
        let names = typing.map { people.name(of: $0.userId) ?? nobody }
        guard typing.count == 1 else {
            let sorted = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return .several(names: sorted.joined(separator: ", "))
        }
        // Someone who took their words back has empty ones.
        return TypingLine(name: names[0], phrase: first.phrase)
    }

    /// Follows them until the session ends or the task is cancelled. Nobody types after that.
    func follow(_ session: FfiSession) async throws {
        defer { byChannel = [:] }
        let activity = session.observeActivity()
        try show(activity.snapshot())
        try await PapoModel.follow(activity) { try show($0) }
    }

    private func show(_ activity: FfiActivitySnapshot) throws {
        let typing = try activity.view(userIds: []).typing
        let now = Dictionary(typing.map { ($0.channelId, $0.people) }, uniquingKeysWith: +)
        // Told also whenever anyone comes or goes, and a line on screen depends on it.
        if now != byChannel { byChannel = now }
    }
}

extension FfiActivitySubscription: SdkSubscription {}
