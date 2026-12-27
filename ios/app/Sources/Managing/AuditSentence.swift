//! An entry of the audit log as a sentence. The SDK says what was done; the names in it that can narrow
//! the log are links, which mean something to whoever draws it with an `OpenURLAction`.

import PapoFFI
import PapoModel
import SwiftUI

struct AuditSentence {
    let text: Text
    /// Those in it, for whoever cannot touch a word.
    let links: [(name: String, link: AuditLink)]

    init(_ event: FfiAuditEvent, names: AuditNames) {
        let pieces = Pieces(event, names)
        text = Text(pieces.sentence)
        links = pieces.mentioned.compactMap { piece in piece.link.map { (piece.name, $0) } }
    }
}

/// A name in a sentence.
private struct Piece {
    let name: String
    var link: AuditLink?
    /// Of something that has a name, and not only a word for it.
    var isKnown = true

    var words: AttributedString {
        var words = AttributedString(name)
        if isKnown { words.inlinePresentationIntent = .stronglyEmphasized }
        words.link = link?.url
        return words
    }
}

private struct Pieces {
    let event: FfiAuditEvent
    let names: AuditNames

    init(_ event: FfiAuditEvent, _ names: AuditNames) { (self.event, self.names) = (event, names) }

    // MARK: - Names

    var actor: Piece {
        guard let username = event.actor else {
            return Piece(name: String(localized: "Someone"), isKnown: false)
        }
        return Piece(name: names.name(ofUsername: username), link: .person("@\(username)"))
    }

    var target: Piece {
        let someone = String(localized: "someone")
        guard let id = event.target else { return Piece(name: someone, isKnown: false) }
        guard let person = names.person(id) else {
            // Not on the server any more: the ID is all there is.
            return Piece(name: someone, link: .person(id))
        }
        return Piece(name: person.name, link: .person("@\(person.username)"))
    }

    var channel: Piece { channel(named: nil) }

    /// `written` is what the log calls it, for one that is gone.
    private func channel(named written: String?) -> Piece {
        let name = event.channel.flatMap(names.channel) ?? written.map { "#\($0)" }
        guard let name else {
            return Piece(name: String(localized: "a channel"), isKnown: false)
        }
        return Piece(name: name, link: event.channel.map { .channel(id: $0) })
    }

    private func role(_ id: String?, named written: String? = nil) -> AttributedString {
        let name = id.flatMap(names.role) ?? written
        return Piece(name: name ?? String(localized: "a role"), isKnown: name != nil).words
    }

    private func thing(_ name: String?) -> AttributedString {
        Piece(name: name ?? String(localized: "something"), isKnown: name != nil).words
    }

    /// The people and the channel in the sentence. An entry can say more than its sentence does.
    var mentioned: [Piece] {
        [hasActor ? actor : nil, hasTarget ? target : nil, hasChannel ? channel : nil]
            .compactMap(\.self)
    }

    private var hasActor: Bool {
        switch event.deed {
        case .messageBlocked, .message(_, byWebhook: true): false
        default: true
        }
    }

    private var hasTarget: Bool {
        switch event.deed {
        case .messageBlocked, .roleMember, .ban, .passwordReset: true
        default: false
        }
    }

    private var hasChannel: Bool {
        switch event.deed {
        case .message, .pin, .messageBlocked, .upload, .channel, .channelMoved: true
        case .webhook(change: .created, _): true
        default: false
        }
    }

    private func emoji(_ name: String?) -> AttributedString { thing(name.map { ":\($0):" }) }

    // MARK: - Sentences

    var sentence: LocalizedStringKey {
        let actor = actor.words
        return switch event.deed {
        case .message(let change, let byWebhook): message(change, byWebhook: byWebhook)
        case .pin(pinned: true): "\(actor) pinned a message in \(channel.words)"
        case .pin(pinned: false): "\(actor) unpinned a message in \(channel.words)"
        case .messageBlocked:
            "Moderation stopped a message by \(target.words) in \(channel.words)"
        case .upload(let name):
            "\(actor) sent \(name.map(thing) ?? file) in \(channel.words)"
        case .channel(let change, let name): changed(channel(named: name).words, change)
        case .channelMoved(let name): "\(actor) moved \(channel(named: name).words)"
        case .channelAccess(let id, removed: false):
            "\(actor) gave \(role(id)) access to a channel"
        case .channelAccess(let id, removed: true):
            "\(actor) took away \(role(id))’s access to a channel"
        case .role(let change, let name): role(change, role(nil, named: name))
        case .roleMember(let id, given: true): "\(actor) gave \(role(id)) to \(target.words)"
        case .roleMember(let id, given: false): "\(actor) took \(role(id)) from \(target.words)"
        case .ban(banned: true): "\(actor) banned \(target.words)"
        case .ban(banned: false): "\(actor) let \(target.words) back in"
        case .passwordReset: "\(actor) reset \(target.words)’s password"
        case .passwordChanged: "\(actor) changed their password"
        case .registered: "\(actor) joined the server"
        case .ownAccount(let part): own(part)
        case .connectionsDropped(all: true): "\(actor) signed out every connection"
        case .connectionsDropped(all: false): "\(actor) signed out a connection"
        case .emoji(added: true, let name):
            "\(actor) added the emoji \(emoji(name))"
        case .emoji(added: false, let name?):
            "\(actor) deleted the emoji \(emoji(name))"
        case .emoji(added: false, name: nil): "\(actor) deleted an emoji"
        case .server(created: true, let name): "\(actor) created the server \(thing(name))"
        case .server(created: false, _): "\(actor) changed the server’s settings"
        case .webhook(let change, let name): webhook(change, thing(name))
        case .unknown(let action): "\(actor) did \(thing(action))"
        case .unsupported: "\(actor) did \(thing(nil))"
        }
    }

    private var file: AttributedString {
        Piece(name: String(localized: "a file"), isKnown: false).words
    }

    private func message(_ change: FfiAuditChange, byWebhook: Bool) -> LocalizedStringKey {
        let (actor, channel) = (actor.words, channel.words)
        return switch (change, byWebhook) {
        case (.created, false): "\(actor) sent a message in \(channel)"
        case (.updated, false): "\(actor) edited a message in \(channel)"
        case (.deleted, false): "\(actor) deleted a message in \(channel)"
        case (.created, true): "A webhook sent a message in \(channel)"
        case (.updated, true): "A webhook edited a message in \(channel)"
        case (.deleted, true): "A webhook deleted a message in \(channel)"
        }
    }

    private func changed(
        _ channel: AttributedString, _ change: FfiAuditChange
    ) -> LocalizedStringKey {
        switch change {
        case .created: "\(actor.words) created \(channel)"
        case .updated: "\(actor.words) changed \(channel)"
        case .deleted: "\(actor.words) deleted \(channel)"
        }
    }

    private func role(_ change: FfiAuditChange, _ role: AttributedString) -> LocalizedStringKey {
        switch change {
        case .created: "\(actor.words) created the role \(role)"
        case .updated: "\(actor.words) changed the role \(role)"
        case .deleted: "\(actor.words) deleted \(role)"
        }
    }

    private func own(_ part: FfiAuditAccountPart) -> LocalizedStringKey {
        switch part {
        case .profile: "\(actor.words) changed their profile"
        case .photo: "\(actor.words) changed their photo"
        case .banner: "\(actor.words) changed their banner"
        case .status: "\(actor.words) changed their status"
        case .settings: "\(actor.words) changed their settings"
        }
    }

    private func webhook(
        _ change: FfiAuditChange, _ name: AttributedString
    ) -> LocalizedStringKey {
        switch change {
        case .created: "\(actor.words) made the webhook \(name) in \(channel.words)"
        case .updated: "\(actor.words) changed the webhook \(name)"
        case .deleted: "\(actor.words) revoked the webhook \(name)"
        }
    }
}
