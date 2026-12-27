//! The addresses that stand for a person or a channel in the sentences of an audit log, so that a
//! tap on one narrows the log to it. They mean something only inside the app.

public import Foundation

public enum AuditLink: Hashable, Sendable {
    /// What to look for them by: `@username`, or an ID.
    case person(String)
    case channel(id: String)

    private static let personScheme = "papo-audit-person"
    private static let channelScheme = "papo-audit-channel"

    /// Nil for the address of anything else.
    public init?(_ url: URL) {
        guard let scheme = url.scheme,
            let what = String(url.absoluteString.dropFirst(scheme.count + 1))
                .removingPercentEncoding
        else { return nil }
        switch scheme {
        case Self.personScheme: self = .person(what)
        case Self.channelScheme: self = .channel(id: what)
        default: return nil
        }
    }

    public var url: URL? {
        let (scheme, what) =
            switch self {
            case .person(let text): (Self.personScheme, text)
            case .channel(let id): (Self.channelScheme, id)
            }
        return what.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
            .flatMap { URL(string: "\(scheme):\($0)") }
    }
}

extension AuditLog {
    /// Narrows the log to what the link stands for. The other filters stay.
    public func narrow(to link: AuditLink) {
        switch link {
        case .person(let text): person = text
        case .channel(let id): filter.channel = id
        }
    }
}
