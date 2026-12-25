//! Makes a `MessageText` from the SDK's parsed tree. It keeps every word, but not every shape: what
//! would take hundreds of views or a column too narrow to read becomes plain lines instead.

import Foundation
public import PapoFFI

extension MessageText {
    public init(_ blocks: [FfiBlock]) {
        var reader = MessageTextReader()
        let read =
            MessageTextReader.pieces(in: blocks) > MessageTextReader.mostPieces
            ? [.paragraph(MessageTextReader.lines(of: blocks))]
            : reader.blocks(blocks, depth: 0)
        self.init(blocks: read)
    }

    /// The text beside a card, with the lines that the SDK wants cut at the width there is.
    init(_ text: FfiCardText) {
        let read = MessageText(text.blocks)
        let cut = Set(text.singleLines.compactMap(Int.init(exactly:)))
        // Too many pieces became one paragraph, which holds more than a link.
        guard !cut.isEmpty, read.blocks.count == text.blocks.count else {
            self = read
            return
        }
        self.init(
            blocks: zip(read.blocks.indices, read.blocks).map { index, block in
                if case .paragraph(let runs) = block, cut.contains(index) {
                    .oneLine(runs)
                } else {
                    block
                }
            })
    }

    private init(blocks: [Block]) {
        let runs = blocks.flatMap(\.runs)
        self.blocks = blocks
        mentioned = Set(
            runs.compactMap { run in
                if case .person(let id) = run.content { id } else { nil }
            })
        isLargeEmoji = Self.isLargeEmoji(blocks)
    }

    private static func isLargeEmoji(_ blocks: [Block]) -> Bool {
        guard blocks.count == 1, case .paragraph(let runs) = blocks[0] else { return false }
        var count = 0
        for run in runs {
            switch run.content {
            case .emoji where run.spoiler == nil: count += 1
            case .text(let text) where text.allSatisfy(\.isWhitespace): continue
            default: return false
            }
        }
        return (1...3).contains(count)
    }

    /// The server's emoji in it, by ID, in text order.
    var emojiIds: [String] {
        blocks.flatMap(\.runs).compactMap { run in
            if case .emoji(let id, _) = run.content { id } else { nil }
        }
    }
}

extension MessageText.Block {
    /// The runs of the block and of those in it.
    fileprivate var runs: [MessageText.Run] {
        switch self {
        case .paragraph(let runs), .oneLine(let runs), .heading(_, let runs): runs
        case .quote(let blocks): blocks.flatMap(\.runs)
        case .list(let items): items.flatMap { $0.blocks.flatMap(\.runs) }
        case .table(let header, let rows): (header + rows.joined()).flatMap(\.runs)
        case .code, .rule, .blankLine: []
        }
    }
}

struct MessageTextReader {
    /// More blocks, list items and cells than anyone writes by hand. Each takes a view, and a
    /// message of 8,192 characters can hold thousands.
    static let mostPieces = 200

    /// Quotes and lists in one another, each a little further in. The SDK allows 64.
    static let mostNested = 4

    /// Emoji with a picture of their own to load and lay out. Any further ones stay names.
    static let mostEmoji = 100

    private var spoilers = 0
    private var emoji = 0

    mutating func blocks(_ blocks: [FfiBlock], depth: Int) -> [MessageText.Block] {
        blocks.map { block($0, depth: depth) }
    }

    private mutating func block(_ block: FfiBlock, depth: Int) -> MessageText.Block {
        switch block {
        case .paragraph(let inlines):
            return .paragraph(runs(inlines))
        case .heading(let level, let inlines):
            return .heading(level: Int(level), runs(inlines))
        case .code(let info, let text):
            return .code(language: info, text: text)
        case .rule:
            return .rule
        case .blankLine:
            return .blankLine
        case .table(let alignments, let header, let rows):
            return .table(
                header: cells(header, alignments), rows: rows.map { cells($0, alignments) })
        case .quote, .listBlock:
            guard depth < Self.mostNested else { return .paragraph(lines(block)) }
            return nested(block, depth: depth)
        }
    }

    private mutating func nested(_ block: FfiBlock, depth: Int) -> MessageText.Block {
        switch block {
        case .quote(let inner):
            return .quote(blocks(inner, depth: depth + 1))
        case .listBlock(let start, let items):
            return .list(
                zip(Self.markers(start, items), items).map { marker, item in
                    MessageText.Item(
                        marker: marker, blocks: blocks(item.blocks, depth: depth + 1))
                })
        default:
            return .paragraph(lines(block))
        }
    }

    private mutating func cells(_ row: FfiTableRow, _ alignments: [FfiTableAlignment])
        -> [MessageText.Cell]
    {
        row.cells.enumerated().map { column, cell in
            let alignment: MessageText.Cell.Alignment =
                switch alignments.indices.contains(column) ? alignments[column] : .left {
                case .left: .left
                case .center: .center
                case .right: .right
                }
            return MessageText.Cell(runs: runs(cell.inlines), alignment: alignment)
        }
    }

    private static func markers(_ start: UInt64?, _ items: [FfiListItem]) -> [MessageText.Marker] {
        items.enumerated().map { index, item in
            if let isDone = item.task { return .task(isDone: isDone) }
            // A list may be numbered up to the largest number there is.
            return start.map { .number($0 &+ UInt64(index)) } ?? .bullet
        }
    }
}

// MARK: Runs

extension MessageTextReader {
    private mutating func runs(_ inlines: [FfiInline], spoiler: Int? = nil) -> [MessageText.Run] {
        var runs: [MessageText.Run] = []
        for inline in inlines {
            switch inline {
            case .text(let text, let style, let link):
                var run = MessageText.Run(.text(text), style, spoiler: spoiler)
                run.link = link.flatMap(URL.init(string:))
                runs.append(run)
            case .code(let text):
                runs.append(MessageText.Run(content: .code(text), spoiler: spoiler))
            case .lineBreak:
                runs.append(MessageText.Run(content: .text("\n"), spoiler: spoiler))
            case .mention(.user(let id), _, let style):
                runs.append(MessageText.Run(.person(id), style, spoiler: spoiler))
            case .mention(.everyone, _, let style):
                runs.append(MessageText.Run(.everyone, style, spoiler: spoiler))
            case .customEmoji(let id, let name):
                emoji += 1
                let isDrawn = emoji <= Self.mostEmoji
                runs.append(
                    MessageText.Run(
                        content: isDrawn ? .emoji(id: id, name: name) : .text(name),
                        spoiler: spoiler))
            case .spoiler(let children):
                // One inside another opens with it.
                runs += self.runs(children, spoiler: spoiler ?? nextSpoiler())
            }
        }
        return runs.merged
    }

    private mutating func nextSpoiler() -> Int {
        defer { spoilers += 1 }
        return spoilers
    }
}

extension MessageText.Run {
    fileprivate init(_ content: Content, _ style: FfiTextStyle, spoiler: Int?) {
        self.init(
            content: content, isBold: style.bold, isItalic: style.italic,
            isStruckThrough: style.strikethrough, spoiler: spoiler)
    }

    /// Both in one, or nil unless they are text that looks the same.
    fileprivate func joined(with next: MessageText.Run) -> MessageText.Run? {
        guard case .text(let words) = content, case .text(let more) = next.content else {
            return nil
        }
        var both = next
        both.content = content
        guard both == self else { return nil }
        both.content = .text(words + more)
        return both
    }
}

extension [MessageText.Run] {
    /// With text that looks the same in one run. Every line is a run of its own in the SDK's tree,
    /// and thousands of them take a screen tens of milliseconds to put together.
    fileprivate var merged: [MessageText.Run] {
        reduce(into: []) { merged, run in
            if let both = merged.last?.joined(with: run) {
                merged[merged.count - 1] = both
            } else {
                merged.append(run)
            }
        }
    }
}

// MARK: Plain lines

extension MessageTextReader {
    /// Everything in `blocks` as lines of text, with the marks of its lists.
    static func lines(of blocks: [FfiBlock]) -> [MessageText.Run] {
        var reader = MessageTextReader()
        return reader.lines(blocks)
    }

    /// How many views it takes to draw `blocks`, about.
    static func pieces(in blocks: [FfiBlock]) -> Int {
        blocks.reduce(0) { count, block in
            switch block {
            case .quote(let inner): count + 1 + pieces(in: inner)
            case .listBlock(_, let items):
                items.reduce(count) { $0 + 1 + pieces(in: $1.blocks) }
            case .table(_, let header, let rows):
                rows.reduce(count + header.cells.count) { $0 + $1.cells.count }
            case .paragraph, .heading, .code, .rule, .blankLine: count + 1
            }
        }
    }

    private mutating func lines(_ blocks: [FfiBlock]) -> [MessageText.Run] {
        join(blocks.map { lines($0) }, with: "\n")
    }

    private mutating func lines(_ block: FfiBlock) -> [MessageText.Run] {
        switch block {
        case .paragraph(let inlines), .heading(_, let inlines):
            return runs(inlines)
        case .quote(let inner):
            return lines(inner)
        case .listBlock(let start, let items):
            let markers = Self.markers(start, items)
            return join(
                zip(markers, items).map { marker, item in
                    [MessageText.Run(content: .text(marker.sign + " "))] + lines(item.blocks)
                }, with: "\n")
        case .code(_, let text):
            return [MessageText.Run(content: .code(text))]
        case .table(_, let header, let rows):
            return join(
                ([header] + rows).map { row in
                    join(row.cells.map { runs($0.inlines) }, with: "\t")
                }, with: "\n")
        case .rule:
            return [MessageText.Run(content: .text("———"))]
        case .blankLine:
            return []
        }
    }

    private func join(_ parts: [[MessageText.Run]], with separator: String) -> [MessageText.Run] {
        Array(parts.joined(separator: [MessageText.Run(content: .text(separator))])).merged
    }
}

extension MessageText.Marker {
    /// What stands before the item in plain text, and in the row.
    public var sign: String {
        switch self {
        case .bullet: "•"
        case .number(let number): "\(number)."
        case .task(let isDone): isDone ? "☑" : "☐"
        }
    }
}
