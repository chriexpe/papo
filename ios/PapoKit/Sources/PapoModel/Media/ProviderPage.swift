//! What the page with a provider's player may do inside the app: be that player, and load what the player
//! is made of. Whether an address is still the player is the SDK's to say. Asking WebKit's questions and
//! carrying out the answers is the app's.

public import Foundation
public import PapoFFI

public struct ProviderPage: Sendable {
    /// Whether the player's document came. What is refused from then on leaves it as it is.
    public var hasArrived = false

    private let player: FfiProviderPlayer

    public init(_ player: FfiProviderPlayer) { self.player = player }

    /// Where the page wants to load something.
    public enum Place: Sendable {
        /// In place of itself.
        case page
        /// In a frame inside it.
        case frame
        /// In a window of its own.
        case window
    }

    public enum Answer: Hashable, Sendable {
        case load
        case refuse
        /// Not here, but where the app's other links open.
        case openOutside(URL)
        /// The player cannot be had.
        case fail
    }

    /// Whether the page may go to `address`. `isWanted` says that the person tapped a link, and that it
    /// is not the page's own idea.
    public func answer(
        to address: URL?, in place: Place, isWanted: Bool, isDownload: Bool = false
    ) -> Answer {
        guard let address else { return refusal(in: place) }
        let scheme = address.scheme?.lowercased()
        switch place {
        case .page:
            if isDownload { return refusal(in: .page) }
            if keeps(address) { return .load }
            let isWebPage = scheme == "https" || scheme == "http"
            return isWanted && isWebPage ? .openOutside(address) : refusal(in: .page)
        case .frame:
            // Players also make frames without an address, which they fill themselves.
            let isEmpty = ["about:blank", "about:srcdoc"].contains(address.absoluteString)
            return !isDownload && (scheme == "https" || isEmpty) ? .load : .refuse
        case .window:
            return isWanted && scheme == "https" ? .openOutside(address) : .refuse
        }
    }

    /// Whether what came from `address` may show. `status` is HTTP's, if it has one, and `isFile` says
    /// that it is there to be saved, or nothing that a page can show.
    public func answer(
        toResponseFrom address: URL?, in place: Place, status: Int?, isFile: Bool
    ) -> Answer {
        let isPlayer = place != .page || address.map { keeps($0) } == true
        guard isPlayer, !isFile, status.map({ $0 < 400 }) ?? true else {
            return refusal(in: place)
        }
        return .load
    }

    private func keeps(_ address: URL) -> Bool { player.keeps(address: address.absoluteString) }

    private func refusal(in place: Place) -> Answer {
        place == .page && !hasArrived ? .fail : .refuse
    }
}
