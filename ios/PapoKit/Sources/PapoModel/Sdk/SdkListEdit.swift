//! The list edits every generated diff maps to, and the one way to apply them.
//! Order, identity and when to reset are the SDK's; nothing here sorts or decides.

/// One edit of a list. Each index refers to the list as the edit before it left it.
public enum SdkListEdit<Item> {
    case append([Item])
    case clear
    case pushFront(Item)
    case pushBack(Item)
    case popFront
    case popBack
    case insert(UInt64, Item)
    case set(UInt64, Item)
    case remove(UInt64)
    case truncate(UInt64)
    case reset([Item])
}

extension SdkListEdit: Sendable where Item: Sendable {}

extension SdkListEdit {
    /// The same edit of a list that holds `other(item)` for each item.
    func map<Other>(_ other: (Item) async -> Other) async -> SdkListEdit<Other> {
        switch self {
        case .append(let items): .append(await items.mapInOrder(other))
        case .clear: .clear
        case .pushFront(let item): .pushFront(await other(item))
        case .pushBack(let item): .pushBack(await other(item))
        case .popFront: .popFront
        case .popBack: .popBack
        case .insert(let index, let item): .insert(index, await other(item))
        case .set(let index, let item): .set(index, await other(item))
        case .remove(let index): .remove(index)
        case .truncate(let length): .truncate(length)
        case .reset(let items): .reset(await items.mapInOrder(other))
        }
    }
}

extension Sequence {
    /// As `map`, one element after the other.
    func mapInOrder<Other>(_ other: (Element) async -> Other) async -> [Other] {
        var others: [Other] = []
        for element in self { others.append(await other(element)) }
        return others
    }
}

/// An edit that does not fit the list. It names no content, so it is safe to log.
public enum SdkListError: Error {
    case indexOutOfBounds
}

extension Array {
    /// Applies a whole batch. When one edit does not fit, the list stays as it was.
    public mutating func apply(_ edits: [SdkListEdit<Element>]) throws(SdkListError) {
        var edited = self
        for edit in edits {
            try edited.apply(edit)
        }
        self = edited
    }

    private mutating func apply(_ edit: SdkListEdit<Element>) throws(SdkListError) {
        switch edit {
        case .append(let items):
            append(contentsOf: items)
        case .clear:
            removeAll()
        case .pushFront(let item):
            insert(item, at: 0)
        case .pushBack(let item):
            append(item)
        case .popFront:
            remove(at: try position(0, below: count))
        case .popBack:
            guard popLast() != nil else { throw .indexOutOfBounds }
        case .insert(let index, let item):
            insert(item, at: try position(index, below: count + 1))
        case .set(let index, let item):
            self[try position(index, below: count)] = item
        case .remove(let index):
            remove(at: try position(index, below: count))
        case .truncate(let length):
            removeSubrange(try position(length, below: count + 1)...)
        case .reset(let items):
            self = items
        }
    }

    /// The array position for an index from the SDK, which must be below `limit`.
    private func position(_ index: UInt64, below limit: Int) throws(SdkListError) -> Int {
        guard let position = Int(exactly: index), position < limit else {
            throw .indexOutOfBounds
        }
        return position
    }
}
