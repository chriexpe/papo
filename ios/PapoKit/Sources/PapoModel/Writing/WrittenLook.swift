//! How the text in the field looks while it is written: which words are bold, code or a mention, as they
//! will be once they are sent, with the signs for it still there. What the signs mean is the SDK's to
//! say. All positions count UTF-16 units, as text views do.

public import PapoFFI

public struct WrittenLook: Equatable, Sendable {
    /// In text order, without gaps in between. Words that nothing is said of have a plain one.
    public let runs: [Run]

    public struct Run: Hashable, Sendable {
        public let range: Range<Int>
        public let style: Style
    }

    public struct Style: Hashable, Sendable {
        public fileprivate(set) var isBold = false
        public fileprivate(set) var isItalic = false
        public fileprivate(set) var isStruckThrough = false
        public fileprivate(set) var isCode = false
        public fileprivate(set) var isLink = false
        public fileprivate(set) var isQuoted = false
        /// A person, or everyone.
        public fileprivate(set) var isMention = false
        /// From 1, the largest.
        public fileprivate(set) var headingLevel: Int?

        /// Of words that nothing is said of.
        public init() {}
    }

    public init(of draft: DraftText) {
        let spans = draft.analysis?.preview ?? []
        runs = Self.runs(of: spans, length: draft.text.utf16.count)
    }

    private static func runs(of spans: [FfiPreviewSpan], length: Int) -> [Run] {
        guard length > 0 else { return [] }
        var styles = Array(repeating: Style(), count: length)
        for span in spans {
            for index in span.range.utf16.clamped(to: 0..<length) { styles[index].take(span.kind) }
        }
        let starts = [0] + (1..<length).filter { styles[$0] != styles[$0 - 1] }
        let ends = starts.dropFirst() + [length]
        return zip(starts, ends).map { Run(range: $0..<$1, style: styles[$0]) }
    }
}

extension WrittenLook.Style {
    fileprivate mutating func take(_ kind: FfiPreviewKind) {
        switch kind {
        case .heading(let level): headingLevel = Int(level)
        case .bold: isBold = true
        case .italic: isItalic = true
        case .strikethrough: isStruckThrough = true
        case .code, .codeBlock: isCode = true
        case .link: isLink = true
        case .blockQuote: isQuoted = true
        case .mention: isMention = true
        // Hidden, it could not be written.
        case .spoiler: break
        }
    }
}
