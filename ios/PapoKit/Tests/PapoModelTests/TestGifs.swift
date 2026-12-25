//! GIFs as GIPHY describes them, for tests. None of their addresses is ever asked.

import PapoFFI

extension FfiGif {
    static func test(_ id: String, width: UInt32 = 200, height: UInt32 = 100) -> FfiGif {
        FfiGif(
            id: id, url: "https://media.giphy.com/media/\(id)/giphy.gif",
            pageUrl: "https://giphy.com/gifs/\(id)", title: "GIF \(id)", width: width,
            height: height, previewUrl: "https://media.giphy.com/media/\(id)/200w.gif",
            previewWidth: width, previewHeight: height)
    }
}
