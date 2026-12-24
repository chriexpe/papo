//! Saving a server from an address a person typed.

import Foundation
public import PapoFFI

/// Why a server was not added.
public enum AddServerProblem: Error, Equatable {
    case invalidAddress
    case unreachable
    /// Something answers there, and it is not Papo.
    case notPapo
    /// A new server that nobody has given a name and an owner yet.
    case notSetUp
    case failed
}

extension FfiClient {
    /// Saves the server at `typed` and gives its ID. A server that is saved already is only found.
    ///
    /// An address without a scheme gets `https`.
    public func addServer(
        typed: String, saved: [FfiSavedServer]
    ) async throws(AddServerProblem) -> String {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let canonical = try? canonicalServerAddress(address: address) else {
            throw .invalidAddress
        }
        if let known = saved.first(where: { $0.id == canonical.id }) { return known.id }
        do {
            return try await addServer(address: address, addedAtUs: .unixMicrosecondsNow).id
        } catch {
            throw AddServerProblem(error)
        }
    }
}

extension AddServerProblem {
    fileprivate init(_ error: any Error) {
        guard case FfiDiscoveryError.Failed(let kind, let reason) = error else {
            self = .failed
            return
        }
        self =
            switch kind {
            case .notSetUp: .notSetUp
            case .notPapo: .notPapo
            case .unreachable: .unreachable
            case .unsupported, nil: reason == .InvalidInput ? .invalidAddress : .failed
            }
    }
}
