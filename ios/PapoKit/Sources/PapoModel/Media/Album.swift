//! How the files of one message are arranged: several pictures as one album, and everything else below
//! it. The cells of an album are the SDK's, the same on every device. Drawing them is the app's.

public import Foundation
public import PapoFFI

#if canImport(CoreGraphics)
    // Sizes can be compared only with this. On Linux, Foundation has it.
    import CoreGraphics
#endif

/// Each file goes by its place in the message, by which the SDK knows those it still has to send.
public struct FileArrangement: Equatable, Sendable {
    /// The pictures of the album, in the message's order. Empty when there are fewer than two.
    public let album: [Int]
    /// All other files in the message's order, each by itself.
    public let others: [Int]

    /// `arePictures` tells it of every file of the message.
    init(arePictures: [Bool]) {
        let all = Array(arePictures.indices)
        let pictures = all.filter { arePictures[$0] }
        let isAlbum = pictures.count > 1
        album = isAlbum ? pictures : []
        others = isAlbum ? all.filter { !arePictures[$0] } : all
    }
}

extension MessageRow {
    /// The same while the message goes as once the server has it, so that its row stays as high.
    public var arrangement: FileArrangement {
        FileArrangement(
            arePictures: unsentAttachments.isEmpty
                ? attachments.map { $0.showing == .picture } : unsentAttachments.map(\.isPicture))
    }
}

/// The room of an album in a row. It follows from the number of pictures and the width alone, so a row
/// never changes height when a picture arrives.
public struct AlbumBox: Equatable, Sendable {
    public let size: CGSize
    /// Where the first pictures are drawn, one in each.
    public let cells: [CGRect]
    /// How many pictures have no cell. The last cell counts them.
    public let more: Int

    /// Nil for fewer than two pictures. `columnWidth` in points; one without an end gives the largest
    /// box.
    public init?(count: Int, columnWidth: CGFloat) {
        // Refused only for bounds that are not positive, and these are.
        guard
            let album = try? albumLayout(
                count: UInt32(clamping: count), bounds: PictureBox.bounds(columnWidth: columnWidth))
        else { return nil }
        size = CGSize(width: Double(album.bounds.widthPt), height: Double(album.bounds.heightPt))
        cells = album.cells.map { cell in
            CGRect(
                x: Double(cell.xPt), y: Double(cell.yPt), width: Double(cell.widthPt),
                height: Double(cell.heightPt))
        }
        more = Int(album.more)
    }

    /// Whether this cell counts the pictures without one.
    public func counts(in cell: Int) -> Bool { more > 0 && cell == cells.count - 1 }

    /// Which picture of the album a tap on a cell shows: its own, and on the cell that counts the rest
    /// the first of those.
    public func picture(tapped cell: Int) -> Int {
        counts(in: cell) ? cell + 1 : cell
    }
}
