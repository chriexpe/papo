//! One thing that somebody changes about a webhook. Its channel is not among them: every server keeps
//! a webhook in the channel that it was made for.

public struct WebhookChange: Sendable {
    public let webhookId: String
    public let step: Step

    public enum Step: Sendable {
        /// The name that its messages show. Empty for the one that it was made with.
        case name(String)
        case picture(ChosenPicture, PictureCrop)
        case noPicture
        /// Its token works no longer, and it is gone.
        case revoke
    }

    public init(_ step: Step, of webhookId: String) {
        (self.step, self.webhookId) = (step, webhookId)
    }

    /// What it changes. Two changes of one part would race each other.
    public struct Part: Hashable, Sendable {
        public let webhookId: String
        public let aspect: Aspect

        public init(_ aspect: Aspect, of webhookId: String) {
            (self.aspect, self.webhookId) = (aspect, webhookId)
        }
    }

    public enum Aspect: Hashable, Sendable {
        case name, picture, existence
    }

    public var part: Part {
        let aspect: Aspect =
            switch step {
            case .name: .name
            case .picture, .noPicture: .picture
            case .revoke: .existence
            }
        return Part(aspect, of: webhookId)
    }
}
