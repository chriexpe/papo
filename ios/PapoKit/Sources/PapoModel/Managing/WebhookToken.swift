//! The secret with which another app posts as a webhook. The server gives it out once.

import PapoFFI

/// Only `text` says it: neither a log nor a failed test that prints this does.
public struct WebhookToken: Sendable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable
{
    private let secret: SecretBytes

    init(_ secret: SecretBytes) { self.secret = secret }

    /// For the screen and the clipboard, when the person asks for it.
    public var text: String { String(decoding: secret, as: UTF8.self) }

    public var description: String { "WebhookToken" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: EmptyCollection<Mirror.Child>()) }
}
