//! A message's text as it was written, with its Markdown, for copying.

public import PapoFFI

extension MessageRow {
    /// The people it mentions have their present names in it, as in the composer. An edit that is
    /// still on its way counts already. Empty once the session is closed.
    public func markdown(in session: FfiSession) -> String {
        let written =
            if case .edit(_, let text, _)? = pending?.kind { text } else {
                message?.snapshot().content ?? ""
            }
        return (try? session.decodeComposerMentions(wire: written).text) ?? ""
    }
}
