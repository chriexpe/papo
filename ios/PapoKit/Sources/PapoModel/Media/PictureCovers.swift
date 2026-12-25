//! Which covered pictures a person uncovered: a spoiler, or what the server calls sensitive. Kept as
//! long as whoever shows them lives.

public import Observation
public import PapoFFI

@MainActor
@Observable
public final class PictureCovers {
    /// By the attachment's ID.
    private var lifted: Set<String> = []

    public init() {}

    /// Whether the picture must not be seen yet.
    public func hide(_ attachment: FfiAttachment) -> Bool {
        attachment.hiddenUntilRevealed && !(attachment.id.map(lifted.contains) ?? false)
    }

    /// Uncovers this one alone.
    public func lift(_ attachment: FfiAttachment) {
        guard let id = attachment.id else { return }
        lifted.insert(id)
    }
}
