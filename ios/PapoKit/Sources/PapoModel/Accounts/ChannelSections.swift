//! A server's channels under their categories, as the server orders them.

public import PapoFFI

/// Channels that stand together: those of one category, or some that have none.
public struct ChannelSection: Equatable, Identifiable, Sendable {
    /// The first channel's when there is no category. A channel is in one section only.
    public let id: String
    /// Nil for channels without a category.
    public let category: FfiChannelItem?
    public let channels: [FfiChannelItem]

    /// The category's.
    public var name: String? { category?.name }
}

extension [FfiChannelItem] {
    /// In the server's order. A category stands where the server put it, with its channels under
    /// it; channels without one stay where they are. Categories without a channel are left out,
    /// unless they are asked for.
    public func sections(withEmptyCategories: Bool = false) -> [ChannelSection] {
        let categories = Set(lazy.filter { $0.kind == .category }.map(\.id))
        let children = Dictionary(grouping: self) { channel in
            channel.parentId.flatMap { categories.contains($0) ? $0 : nil }
        }
        var sections: [ChannelSection] = []
        var loose: [FfiChannelItem] = []
        func endLoose() {
            guard let first = loose.first else { return }
            sections.append(ChannelSection(id: first.id, category: nil, channels: loose))
            loose = []
        }
        for channel in self {
            if channel.kind == .category {
                let channels = children[channel.id, default: []]
                guard withEmptyCategories || !channels.isEmpty else { continue }
                endLoose()
                sections.append(
                    ChannelSection(id: channel.id, category: channel, channels: channels))
            } else if channel.parentId.map(categories.contains) != true {
                loose.append(channel)
            }
        }
        endLoose()
        return sections
    }
}
