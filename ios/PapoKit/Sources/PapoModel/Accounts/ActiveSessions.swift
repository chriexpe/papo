//! Where one account is signed in, as its server lists it, and ending that. The server names no device
//! and does not say which session is this one, so nothing here does.

public import Foundation
public import Observation
public import PapoFFI

/// The sessions of one account. Make one when their page opens; nobody tells of a session that comes
/// or goes, so `read` asks for them.
@MainActor
@Observable
public final class ActiveSessions {
    public struct Session: Identifiable, Equatable, Sendable {
        public let id: String
        /// Nil when the server does not say, or in a way nobody can read. So is `end`.
        public let start: Date?
        /// When it ends by itself, unless its device comes back before that.
        public let end: Date?

        /// The end of its ID, by which a person can tell it from the others.
        public var mark: String { String(id.suffix(8)) }
    }

    public enum Problem: Equatable, Sendable {
        case notRead
        /// The session with this ID. The server may have ended it and only not said so.
        case notEnded(String)
    }

    /// The latest first. Nil until the server listed them.
    public private(set) var sessions: [Session]?
    public private(set) var isReading = false
    /// What went wrong last, until something is tried again.
    public private(set) var problem: Problem?

    /// The sessions that are being ended.
    private var ending: Set<String> = []
    @ObservationIgnored private let auth: FfiAuth
    /// The reading that goes on, and whether somebody asked for one since it last began.
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var isAskedFor = false

    public init(session: FfiSession) {
        auth = session.auth()
    }

    public func isEnding(_ id: String) -> Bool { ending.contains(id) }

    /// Reads all of them again, and returns once an answer is there that was asked for after this call.
    /// It goes on when the caller is cancelled: another one may wait for the same answer.
    public func read() async {
        isAskedFor = true
        if reading == nil {
            isReading = true
            reading = Task {
                while isAskedFor { await readOnce() }
                reading = nil
                isReading = false
            }
        }
        await reading?.value
    }

    /// An answer is dropped when somebody asked again meanwhile: it may only say that there was no
    /// connection yet.
    private func readOnce() async {
        isAskedFor = false
        problem = nil
        do {
            guard let devices = try await auth.connectedDevices().devices else {
                throw FfiError.NotFound
            }
            if isAskedFor { return }
            sessions = devices.compactMap(Session.init)
                .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
        } catch {
            if !isAskedFor { problem = .notRead }
        }
    }

    /// Ends the session with this ID, which signs its device out. Does nothing while that is on its
    /// way.
    ///
    /// Reads them again afterwards: it may have been this one, which only shows when the server is
    /// asked for something. The account then has to sign in again.
    public func end(_ id: String) async {
        guard ending.insert(id).inserted else { return }
        defer { ending.remove(id) }
        problem = nil
        do {
            _ = try await auth.dropConnection(connectionId: id)
        } catch FfiError.Request(.problem(status: 404, _)) {
            // It is over already, which is what was asked for.
        } catch {
            problem = .notEnded(id)
            return
        }
        sessions?.removeAll { $0.id == id }
        await read()
    }
}

extension ActiveSessions.Session {
    /// Nil for one without an ID, which nobody could end.
    fileprivate init?(_ device: FfiConnectedDevice) {
        guard let id = device.id else { return nil }
        self.init(
            id: id, start: device.createdAt.flatMap(Date.init(served:)),
            end: device.expiresAt.flatMap(Date.init(served:)))
    }
}
