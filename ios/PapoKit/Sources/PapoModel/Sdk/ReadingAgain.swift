//! Catching up with what the server took. After such an operation the SDK reads what it touched, and
//! drops that when anything else about the server arrived meanwhile. It says so, and leaves it to its
//! caller to have it read again.

import PapoFFI

extension FfiSession {
    /// Has the SDK read `scope` again until nothing came in between. `refresh` is what the operation
    /// said of it. Gives up on any other failure, and on a server on which too much happens: every
    /// new connection reads all of it.
    func readAgain(_ scope: FfiMetadataScope, after refresh: FfiRefreshStatus) async {
        var refresh = refresh
        for _ in 1...10 where refresh == .warning(reason: .concurrentChange) {
            guard let again = try? await operations().refreshMetadata(scope: scope) else { return }
            refresh = again.status
        }
    }
}
