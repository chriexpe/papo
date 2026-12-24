//! A server's channels under their categories, as Chats lists them.

public import PapoFFI

/// Channels that stand together: those of one category, or some that have none.
public struct ChannelSection: Equatable, Identifiable, Sendable {
    /// The first channel's when there is no category. A channel is in one section only.
    public let id: String
    /// Nil for channels without a category.
    public let name: String?
    public let channels: [FfiChannelItem]
}

extension [FfiChannelItem] {
    /// In the server's order. A category stands where the server put it, with its channels under
    /// it; channels without one stay where they are. Categories without a channel are left out.
    public var sections: [ChannelSection] {
        let categories = Set(lazy.filter { $0.kind == .category }.map(\.id))
        let children = Dictionary(grouping: self) { channel in
            channel.parentId.flatMap { categories.contains($0) ? $0 : nil }
        }
        var sections: [ChannelSection] = []
        var loose: [FfiChannelItem] = []
        func endLoose() {
            guard let first = loose.first else { return }
            sections.append(ChannelSection(id: first.id, name: nil, channels: loose))
            loose = []
        }
        for channel in self {
            if channel.kind == .category {
                guard let channels = children[channel.id] else { continue }
                endLoose()
                sections.append(
                    ChannelSection(id: channel.id, name: channel.name, channels: channels))
            } else if channel.parentId.map(categories.contains) != true {
                loose.append(channel)
            }
        }
        endLoose()
        return sections
    }
}
