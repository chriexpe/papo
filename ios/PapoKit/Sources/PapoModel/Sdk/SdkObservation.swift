//! How Swift follows an SDK subscription: one wait at a time, ended by cancelling the task.
//! The SDK owns ordering, lag and resets; the state that applies the events owns what is shown.

public import PapoFFI

/// A subscription the SDK feeds. Only one `next` may run at a time; a second one fails as busy.
public protocol SdkSubscription: AnyObject, Sendable {
    associatedtype Event: Sendable

    /// The next event, or nil once the SDK ended the subscription or `cancel` was called.
    func next() async throws -> Event?

    /// Ends the subscription and wakes a waiting `next`. May be called at any time, repeatedly.
    func cancel()
}

extension SdkSubscription {
    /// As `next`, but gives nil as soon as the task is cancelled. That ends the subscription.
    func nextUnlessCancelled() async throws -> Event? {
        try await withTaskCancellationHandler {
            try await next()
        } onCancel: {
            cancel()
        }
    }
}

/// Applies every event on the main actor, in order, until the subscription ends.
///
/// The next event is asked for only after the last one was applied, so lag stays in the SDK's
/// bounded queue and comes back as one reset. Cancelling the task ends the wait, which generated
/// code does not do by itself. The subscription is over when this returns.
///
/// Returns when the SDK ended the subscription or the task was cancelled. Throws what the SDK or
/// `apply` threw; cancellation is not a failure.
@MainActor
public func follow<Subscription: SdkSubscription>(
    _ subscription: Subscription,
    apply: @MainActor (Subscription.Event) async throws -> Void
) async throws {
    defer { subscription.cancel() }
    while let event = try await subscription.nextUnlessCancelled(), !Task.isCancelled {
        try await apply(event)
    }
}

/// Lends something that must be released to `body`, and releases it whatever happens.
///
/// Generated calls cannot be abandoned: `open` finishes even when its task was cancelled long ago.
/// What it returns then is released at once, and `body` never sees it.
@MainActor
func withReleased<Resource: Sendable, Result>(
    open: () async throws -> Resource,
    release: (Resource) -> Void,
    body: @MainActor (Resource) async throws -> Result
) async throws -> Result {
    let resource = try await open()
    defer { release(resource) }
    try Task.checkCancellation()
    return try await body(resource)
}

extension FfiAccountCapabilitySubscription: SdkSubscription {}
extension FfiAccountNotificationSubscription: SdkSubscription {}
extension FfiAuthSubscription: SdkSubscription {}
extension FfiCapabilitySubscription: SdkSubscription {}
extension FfiChannelSubscription: SdkSubscription {}
extension FfiConnectionSubscription: SdkSubscription {}
extension FfiConversationBadgeSubscription: SdkSubscription {}
extension FfiDirectMessageSubscription: SdkSubscription {}
extension FfiMediaChanges: SdkSubscription {}
extension FfiMemberGroupSubscription: SdkSubscription {}
extension FfiMemberSubscription: SdkSubscription {}
extension FfiOutgoingChanges: SdkSubscription {}
extension FfiRoleSubscription: SdkSubscription {}
extension FfiServerBadgeSubscription: SdkSubscription {}
extension FfiServerListSubscription: SdkSubscription {}
extension FfiServerMetadataSubscription: SdkSubscription {}
extension FfiTimelineSubscription: SdkSubscription {}
extension FfiTimelineReadingSubscription: SdkSubscription {}
