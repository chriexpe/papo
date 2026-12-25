//! The address that stands for a person in a text on screen, so that a tap on their name can lead
//! to their profile. It means something only inside the app and is never among a message's links.

public import Foundation

public enum PersonLink {
    private static let scheme = "papo-person"

    public static func url(to userId: String) -> URL? {
        URL(string: "\(scheme):\(userId)")
    }

    /// Nil for the address of anything else.
    public static func userId(in url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        return String(url.absoluteString.dropFirst(scheme.count + 1))
    }
}
