//! Whether an account can go on by itself or waits for a person to sign in. The SDK checks and
//! renews sign-ins; `SignIn` is what the person does about one that no longer works.

public import Observation
public import PapoFFI

/// The standing of one saved account. Make another one when the server shows another account, or
/// the same one with another session, and not before: a new one knows nothing of earlier tries.
@MainActor
@Observable
public final class AccountStanding {
    public nonisolated let account: FfiAccountId

    /// There is no sign-in the server takes. Stays so while the person tries, also through a try
    /// that got no answer, until the account is signed in.
    public private(set) var needsSignIn = false

    /// Nil when the account is gone.
    private let auth: FfiAuth?

    public init(client: FfiClient, account: FfiAccountId) {
        self.account = account
        auth = try? client.accountAuth(account: account)
        if let auth { show(auth.state()) }
    }

    /// Follows the account until it is gone or the task is cancelled.
    public func follow() async throws {
        guard let auth else { return }
        let subscription = auth.observe()
        show(auth.state())
        try await PapoModel.follow(subscription) { self.show($0) }
    }

    private func show(_ state: FfiAuthState) {
        switch state {
        case .signedOut, .expired, .needsServerPassword, .unsupported: needsSignIn = true
        case .ready: needsSignIn = false
        // On its way, or the server cannot be asked: that says nothing about the sign-in.
        case .restoring, .signingIn, .needsServer: break
        }
    }
}
