//! The words of a message as its row shows them. A link whose card shows below them can be drawn in
//! three ways, and the person may choose another one while the row stays, so a message with a card is
//! read in all of them at once. The SDK says what each way makes of the text.

import PapoFFI

/// How a link is drawn whose card shows below the text.
public enum CardLinks: String, CaseIterable, Sendable {
    /// As it was written.
    case whole
    /// A link alone on its line stays on that line and is cut where it ends. One between other words
    /// is shortened.
    case oneLine
    /// A link alone on its line is not drawn: the card says where it leads. One between other words is
    /// as in `oneLine`.
    case inCard
}

public struct RowText: Sendable {
    private let whole: MessageText
    /// Nil for a message without a card, whose links are always whole.
    private let besideCard: (oneLine: MessageText, inCard: MessageText)?

    public subscript(links: CardLinks) -> MessageText {
        switch links {
        case .whole: whole
        case .oneLine: besideCard?.oneLine ?? whole
        case .inCard: besideCard?.inCard ?? whole
        }
    }

    /// Everyone it mentions, for looking up their names.
    public var mentioned: Set<String> { whole.mentioned }

    init() {
        whole = MessageText([])
        besideCard = nil
    }

    /// `blocks` are those of `content`. A message that only this device has is nil and has no cards.
    init(_ blocks: [FfiBlock], of content: FfiContent, in message: FfiMessage?) {
        whole = MessageText(blocks)
        if let message,
            let oneLine = content.cardText(message: message, display: .oneLine),
            let inCard = content.cardText(message: message, display: .inCard)
        {
            besideCard = (MessageText(oneLine), MessageText(inCard))
        } else {
            besideCard = nil
        }
    }
}
