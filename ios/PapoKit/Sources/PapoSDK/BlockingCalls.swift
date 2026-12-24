//! Where SDK calls that block their thread run: never on the main thread, nor on the few threads
//! that all of Swift's tasks share.

import Dispatch

private let blockingCalls = DispatchQueue(
    label: "papo.sdk.blocking", qos: .userInitiated, attributes: .concurrent)

/// Runs a blocking call on a thread of its own and waits for it without blocking.
///
/// The call cannot be interrupted: it finishes even when the waiting task is cancelled.
func runBlocking<Value: Sendable>(
    _ call: @escaping @Sendable () throws -> Value
) async throws -> Value {
    try await withCheckedThrowingContinuation { continuation in
        blockingCalls.async {
            continuation.resume(with: Swift.Result { try call() })
        }
    }
}
