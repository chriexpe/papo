//! The links in a message's text, as its menu lists them.

public import Foundation
import PapoFFI

public struct MessageLink: Hashable, Sendable {
    public let url: URL
    /// Whom it leads to, whatever the message calls it: its host, and the rest of its address too
    /// where several links of the message lead to that host.
    public let name: String
    /// The card that stands for it, where that one shows less than there is to read.
    public internal(set) var card: LinkPreview.ID?
}

extension [FfiBlock] {
    /// Each link once, in the order of the text. One inside a spoiler is left out: its name would
    /// give away what the spoiler hides.
    var links: [MessageLink] {
        var found: Set<URL> = []
        let urls = MessageTextReader.lines(of: self).filter { $0.spoiler == nil }
            .compactMap(\.link).filter { found.insert($0).inserted }
        let atPlace = Dictionary(grouping: urls, by: \.place)
        return urls.map { url in
            let isAlone = atPlace[url.place]?.count == 1
            return MessageLink(url: url, name: isAlone ? url.place : url.place + url.rest)
        }
    }
}

extension URL {
    /// The host. A mail address has none and stands for itself.
    fileprivate var place: String { host() ?? path() }

    fileprivate var rest: String {
        path() + (query().map { "?" + $0 } ?? "") + (fragment().map { "#" + $0 } ?? "")
    }
}
