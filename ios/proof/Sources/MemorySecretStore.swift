//! The proof's credential store: kept in memory and gone with the process. An app that keeps real
//! accounts needs the Keychain instead.

import Foundation

actor MemorySecretStore: FfiSecretStore {
    private var secrets: [FfiSecretKey: SecretBytes] = [:]

    /// The actor runs one call at a time, so every earlier write has finished: always settled.
    func read(key: FfiSecretKey) async throws -> FfiSecretRead {
        FfiSecretRead(value: secrets[key], settled: true)
    }

    func write(key: FfiSecretKey, value: SecretBytes) async throws {
        secrets[key] = value
    }

    func delete(key: FfiSecretKey) async throws {
        secrets[key] = nil
    }
}
