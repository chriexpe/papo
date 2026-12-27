//! Moving a channel to another place in the list of its server, and into or out of a category by that.
//! Whether the server knows such a move, and how to ask it, says the SDK.

public import PapoFFI

/// Puts a channel right beside another one, whatever else moves meanwhile.
public struct ChannelMove: Equatable, Sendable {
    public let channelId: String
    /// The category that it is in afterwards.
    let categoryId: String?
    let neighbour: FfiChannelNeighbour
}

/// A channel or category as one row of the whole list, in which a category is followed by its channels.
public struct ListedChannel: Equatable, Identifiable, Sendable {
    public let channel: FfiChannelItem
    /// The category under which it stands.
    public let category: FfiChannelItem?

    public var id: String { channel.id }

    fileprivate var isCategory: Bool { channel.kind == .category }
}

extension [FfiChannelItem] {
    /// Every channel and category, also those without a channel.
    public var listed: [ListedChannel] {
        sections(withEmptyCategories: true).flatMap { section in
            let category = section.category.map { ListedChannel(channel: $0, category: nil) }
            let channels = section.channels.map {
                ListedChannel(channel: $0, category: section.category)
            }
            return [category].compactMap(\.self) + channels
        }
    }

    /// The same list when a channel or its neighbour is not in it.
    func moving(_ move: ChannelMove) -> [FfiChannelItem] {
        let (beside, offset) =
            switch move.neighbour {
            case .before(let id): (id, 0)
            case .after(let id): (id, 1)
            }
        guard let from = firstIndex(where: { $0.id == move.channelId }) else { return self }
        var others = self
        var moved = others.remove(at: from)
        moved.parentId = move.categoryId
        guard let neighbour = others.firstIndex(where: { $0.id == beside }) else { return self }
        others.insert(moved, at: neighbour + offset)
        return others
    }
}

extension [ListedChannel] {
    /// What dropping the row at `index` before the one at `destination` means, both counted as the rows
    /// are now. Nil when it stays where it is.
    ///
    /// The row above decides: under a category or one of its channels, a channel is in that category.
    /// A category never comes between another one and its channels, but goes behind them.
    public func move(from index: Int, to destination: Int) -> ChannelMove? {
        guard destination != index, destination != index + 1 else { return nil }
        let moved = self[index]
        if moved.isCategory { return moveOfCategory(at: index, to: destination) }
        guard let above = self[..<destination].last else {
            return ChannelMove(
                channelId: moved.id, categoryId: nil, neighbour: .before(channelId: self[0].id))
        }
        if above.isCategory { return move(moved, toTopOf: above) }
        return ChannelMove(
            channelId: moved.id, categoryId: above.category?.id,
            neighbour: .after(channelId: above.id))
    }

    /// One row up or down for a channel, and past one channel or category with all of its channels for
    /// a category. Nil at the end of the list.
    public func move(_ id: String, _ step: ListStep) -> ChannelMove? {
        guard let index = firstIndex(where: { $0.id == id }) else { return nil }
        let isCategory = self[index].isCategory
        func isStop(_ row: ListedChannel) -> Bool { !isCategory || row.category == nil }
        switch step {
        case .up:
            return self[..<index].lastIndex(where: isStop).flatMap { move(from: index, to: $0) }
        case .down:
            return self[(index + 1)...].firstIndex(where: isStop).flatMap {
                move(from: index, to: $0 + 1)
            }
        }
    }

    /// Behind the channels of the category. Without one: right behind the category that it leaves. Nil
    /// when it is there already.
    public func move(_ id: String, into categoryId: String?) -> ChannelMove? {
        guard let moved = first(where: { $0.id == id }), moved.category?.id != categoryId else {
            return nil
        }
        let lastInside = self.last { row in
            row.category.map { $0.id == categoryId } ?? false
        }
        guard let beside = lastInside?.id ?? categoryId ?? moved.category?.id else { return nil }
        return ChannelMove(
            channelId: id, categoryId: categoryId, neighbour: .after(channelId: beside))
    }

    private func move(_ moved: ListedChannel, toTopOf category: ListedChannel) -> ChannelMove {
        let firstInside = self.first { $0.category?.id == category.id && $0.id != moved.id }
        return ChannelMove(
            channelId: moved.id, categoryId: category.id,
            neighbour: firstInside.map { .before(channelId: $0.id) }
                ?? .after(channelId: category.id))
    }

    private func moveOfCategory(at index: Int, to destination: Int) -> ChannelMove? {
        let moved = self[index]
        func isOther(_ row: ListedChannel) -> Bool { row.category == nil && row.id != moved.id }
        let above = self[..<destination].last(where: isOther)
        guard above?.id != self[..<index].last(where: isOther)?.id else { return nil }
        guard let beside = above ?? first(where: isOther) else { return nil }
        return ChannelMove(
            channelId: moved.id, categoryId: nil,
            neighbour: above == nil ? .before(channelId: beside.id) : .after(channelId: beside.id))
    }
}
