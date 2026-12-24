//! Opening and shutting down the app's one SDK client. Accounts and everything in them restore on
//! their own afterwards; see `Accounts`.

public import PapoFFI

extension FfiClient {
    /// Opens the client off the main thread. `open` is the generated constructor to use.
    ///
    /// Throws what `open` threw. When the task was cancelled meanwhile, the client is shut down
    /// again and `CancellationError` is thrown.
    public static func opened(
        _ open: @escaping @Sendable () throws -> FfiClient
    ) async throws -> FfiClient {
        let client = try await runBlocking(open)
        guard !Task.isCancelled else {
            _ = try? await client.shutDown()
            throw CancellationError()
        }
        return client
    }

    /// Ends every session and waits until what was admitted is saved, off the main thread.
    ///
    /// Always call this before letting go of the client: dropping it would do the same work on
    /// whichever thread dropped it.
    @discardableResult
    public func shutDown() async throws -> FfiShutdownReport {
        try await runBlocking { try self.shutdown() }
    }
}
