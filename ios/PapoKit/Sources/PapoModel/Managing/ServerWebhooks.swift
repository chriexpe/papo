//! A server's webhooks: which there are, making one, and changing them. No server tells anybody of a
//! change to them, so they are read whenever somebody looks at them.

public import Observation
public import PapoFFI

/// The webhooks of one exact session. Another session gets fresh ones.
@MainActor
@Observable
public final class ServerWebhooks {
    public enum Reading: Equatable, Sendable {
        /// Never read, or on the way for the first time.
        case unread
        /// They could not be read, and nothing is known of them.
        case failed
        /// `all` says what the server said last.
        case read
    }

    /// By the name that they show.
    public private(set) var all: [FfiWebhook] = []
    public private(set) var reading = Reading.unread

    private var changing: Set<WebhookChange.Part> = []
    /// Of those just made, until their page takes them.
    @ObservationIgnored private var tokens: [String: WebhookToken] = [:]
    /// Goes up with every change, so that a list which was read before it is dropped.
    @ObservationIgnored private var revision = 0
    private let session: FfiSession

    init(_ session: FfiSession) { self.session = session }

    /// Nil for one that is not known, or gone.
    public subscript(id: String) -> FfiWebhook? { all.first { $0.id == id } }

    /// Whether the server said that there is none like this any more.
    public func isGone(_ id: String) -> Bool { reading == .read && self[id] == nil }

    /// Whether a change of this part is on its way.
    public func isChanging(_ part: WebhookChange.Part) -> Bool { changing.contains(part) }

    // MARK: - Reading

    /// Asks the server for all of them. When it cannot say, those that are known stay.
    public func read() async {
        // Again when one was changed meanwhile: the answer may be from before that.
        for _ in 1...10 {
            let started = revision
            let answer = try? await session.operations().webhooks()
            guard !Task.isCancelled else { return }
            guard case .webhooks(let list)? = answer?.value else {
                if reading == .unread { reading = .failed }
                return
            }
            guard started == revision else { continue }
            all = (list.webhooks ?? []).filter { $0.revokedAt == nil }.sorted(by: Self.order)
            reading = .read
            // Of one that somebody else revoked before its page opened.
            tokens = tokens.filter { self[$0.key] != nil }
            return
        }
    }

    /// Before another attempt at what failed.
    public func readFromTheStart() async {
        if reading == .failed { reading = .unread }
        await read()
    }

    private static func order(_ first: FfiWebhook, _ second: FfiWebhook) -> Bool {
        let names = (first.shownName ?? "", second.shownName ?? "")
        return names.0 == names.1
            ? (first.id ?? "") < (second.id ?? "")
            : names.0.localizedStandardCompare(names.1) == .orderedAscending
    }

    // MARK: - Making one

    /// Gives back the ID of the new one, whose token waits for `takeToken`. Throws when the server did
    /// not take it. After `Unknown` there may be one all the same, but nobody ever gets its token.
    public func create(name: String, channelId: String) async throws -> String {
        let request = FfiCreateWebhookRequest(channelId: channelId, name: name)
        do {
            let result = try await session.operations().createWebhook(request: request)
            guard case .createdWebhook(let made) = result.value, let id = made.webhook.id else {
                throw FfiOperationError.InvalidData
            }
            tokens[id] = WebhookToken(made.token)
            put(made.webhook)
            return id
        } catch FfiOperationError.Unknown(let reason) {
            await read()
            throw FfiOperationError.Unknown(reason: reason)
        }
    }

    /// The token of a webhook that was just made, once: whoever takes it is the only one who has it.
    public func takeToken(of id: String) -> WebhookToken? { tokens.removeValue(forKey: id) }

    // MARK: - Changing one

    /// Has the server take the change. Does nothing while an earlier change of the same part is on its
    /// way. Revoking one that is gone already is no failure. Throws when the server did not take it or
    /// did not answer; nothing is sent twice.
    public func carryOut(_ change: WebhookChange) async throws {
        guard changing.insert(change.part).inserted else { return }
        defer { changing.remove(change.part) }
        do {
            try await send(change)
        } catch let refusal as FfiOperationError where refusal.saysItIsGone {
            drop(change.webhookId)
            if case .revoke = change.step { return }
            throw refusal
        } catch FfiOperationError.Unknown(let reason) {
            await read()
            throw FfiOperationError.Unknown(reason: reason)
        }
    }

    private func send(_ change: WebhookChange) async throws {
        let operations = session.operations()
        let id = change.webhookId
        let result: FfiOperationResult
        switch change.step {
        case .name(let name):
            result = try await operations.updateWebhook(
                webhookId: id,
                request: FfiUpdateWebhookIdentityRequest(
                    displayName: name, avatar: nil, avatarFormat: nil))
        case .picture(let picture, let crop):
            result = try await operations.updateWebhookImage(
                webhookId: id, source: picture.file, quarterTurns: crop.quarterTurns,
                crop: crop.area)
        case .noPicture:
            result = try await operations.updateWebhook(
                webhookId: id,
                request: FfiUpdateWebhookIdentityRequest(
                    displayName: nil, avatar: "", avatarFormat: ""))
        case .revoke:
            _ = try await operations.deleteWebhook(webhookId: id)
            return drop(id)
        }
        if case .webhook(let changed) = result.value { put(changed) }
    }

    private func put(_ webhook: FfiWebhook) {
        revision += 1
        all.removeAll { $0.id == webhook.id }
        all.append(webhook)
        all.sort(by: Self.order)
    }

    private func drop(_ id: String) {
        revision += 1
        all.removeAll { $0.id == id }
        tokens[id] = nil
    }
}

extension FfiWebhook {
    /// The name that its messages show. Nil when the server said none.
    public var shownName: String? {
        [displayName, name].compactMap(\.self).first { !$0.isEmpty }
    }

    /// Where another app sends its messages.
    public func address(on server: String) -> String? {
        id.flatMap { try? webhookPostUrl(serverAddress: server, webhook: $0) }
    }
}
