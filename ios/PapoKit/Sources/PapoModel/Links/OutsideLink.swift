//! A link that leads out of Papo, as far as the question whether it may needs it: which host it
//! opens, whatever it looks like, and what is left of a mail address that a message wrote. And the
//! host that a person means who types a domain.

public import Foundation

/// A link to a page on the web.
public struct OutsideLink: Hashable, Sendable {
    public let url: URL
    /// The host that opens: what a browser makes of the address, in lower case and with every other
    /// script than Latin in its technical spelling, so that one cannot pass for another.
    public let host: String

    /// Nil for anything that is not a page on the web.
    init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.openedHost
        else { return nil }
        self.url = url
        self.host = host
    }

    /// The whole address, in three parts: `host` is the second as the address spells it. What
    /// stands before it can look like a host too, and is none.
    public var parts: (before: String, host: String, after: String) {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        // The place counts in this very string.
        guard let address = components?.string, let place = components?.rangeOfHost else {
            return (url.absoluteString, "", "")
        }
        return (
            String(address[..<place.lowerBound]), String(address[place]),
            String(address[place.upperBound...])
        )
    }
}

extension URL {
    /// Nil for an address without one.
    var openedHost: String? {
        guard
            let host = URLComponents(url: self, resolvingAgainstBaseURL: false)?.encodedHost,
            !host.isEmpty
        else { return nil }
        // A browser reads what is written in codes before it goes there.
        return (host.removingPercentEncoding ?? host).lowercased()
    }

    /// Of a mail address, only what fills in the mail. A mail app may take other fields for more,
    /// such as the name of a file to attach.
    var mailOnly: URL? {
        guard var mail = URLComponents(url: self, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let kept = (mail.percentEncodedQuery ?? "").split(separator: "&").filter { field in
            let name = field.prefix { $0 != "=" }
            let read = String(name).removingPercentEncoding ?? String(name)
            return ["subject", "body", "cc", "bcc"].contains(read.lowercased())
        }
        mail.percentEncodedQuery = kept.isEmpty ? nil : kept.joined(separator: "&")
        mail.fragment = nil
        return mail.url
    }
}

/// The host that somebody means who types a domain, or pastes the address of a page there. Nil for
/// what names no site: a bare word, a number, or something with a space in it.
public func typedDomain(_ typed: String) -> String? {
    let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !typed.isEmpty, !typed.contains(where: \.isWhitespace) else { return nil }
    guard let url = URL(string: typed.contains("://") ? typed : "https://" + typed),
        let link = OutsideLink(url)
    else { return nil }
    let host = link.host.hasSuffix(".") ? String(link.host.dropLast()) : link.host
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    let isName = labels.allSatisfy { label in
        !label.isEmpty
            && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }
    }
    // A last part that is a number makes all of it an address of a computer.
    guard labels.count > 1, isName, labels.last?.contains(where: \.isLetter) == true else {
        return nil
    }
    return host
}
