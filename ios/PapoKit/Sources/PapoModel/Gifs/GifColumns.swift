//! Where GIFs of different shapes go in columns of the same width. Each one goes to the shortest column,
//! in their order, so that those that come later move none.

import PapoFFI

public struct GifColumns: Equatable, Sendable {
    public struct Tile: Identifiable, Equatable, Sendable {
        /// Its place among the GIFs. GIPHY can give the same one twice.
        public let id: Int
        public let gif: LibraryGif
        /// Its height, where its width is 1.
        public let height: Double
    }

    public let columns: [[Tile]]

    /// Of the space between two tiles, where the width of a column is 1. About what 4 points are on an
    /// iPhone.
    private static let gap = 0.025

    public init(_ gifs: [LibraryGif], count: Int = 2) {
        var columns = Array(repeating: [Tile](), count: count)
        var heights = Array(repeating: 0.0, count: count)
        for (place, gif) in gifs.enumerated() {
            let shortest = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            let height = gif.shape
            columns[shortest].append(Tile(id: place, gif: gif, height: height))
            heights[shortest] += height + Self.gap
        }
        self.columns = columns
    }
}

extension LibraryGif {
    /// Its height as a share of its width, within what still looks like a tile. A square when it is not
    /// known.
    fileprivate var shape: Double {
        guard case .shape(let width, let height) = size else { return 1 }
        return min(max(Double(height) / Double(width), 0.3), 2)
    }
}
