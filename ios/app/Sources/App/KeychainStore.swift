//! Where sign-ins are kept: the device's keychain, one item for each key the SDK names. The SDK
//! decides what a secret is and when it goes.

import Dispatch
import Foundation
import PapoFFI
import Security

/// Its calls run one at a time and finish before the next, so every read is settled.
actor KeychainStore: FfiSecretStore {
    /// The keychain blocks the thread that asks, so it gets one of its own.
    private let queue = DispatchSerialQueue(label: "papo.keychain")

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func read(key: FfiSecretKey) async throws -> FfiSecretRead {
        var query = item(key)
        query[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { return FfiSecretRead(value: nil, settled: true) }
        try check(status)
        return FfiSecretRead(value: found as? Data, settled: true)
    }

    func write(key: FfiSecretKey, value: SecretBytes) async throws {
        let secret: [CFString: Any] = [
            kSecValueData: value,
            // Readable while the phone is locked, but not before it was unlocked once, and never
            // on another device.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(item(key) as CFDictionary, secret as CFDictionary)
        guard status == errSecItemNotFound else { return try check(status) }
        let whole = item(key).merging(secret) { _, new in new }
        try check(SecItemAdd(whole as CFDictionary, nil))
    }

    func delete(key: FfiSecretKey) async throws {
        let status = SecItemDelete(item(key) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func item(_ key: FfiSecretKey) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "papo.sign-in",
            kSecAttrAccount:
                "\(key.account.serverId)/\(key.account.userId)/\(key.generation)",
        ]
    }

    private func check(_ status: OSStatus) throws(FfiSecretStoreError) {
        switch status {
        case errSecSuccess: return
        case errSecNotAvailable: throw .Unavailable
        // The phone is locked and was not unlocked since it started, or the app may not ask.
        case errSecInteractionNotAllowed, errSecAuthFailed, errSecMissingEntitlement:
            throw .AccessDenied
        default: throw .Failed
        }
    }
}
