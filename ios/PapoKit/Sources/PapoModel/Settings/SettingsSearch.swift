//! Which settings a search finds.

import Foundation

/// Whether every word that was typed is in one of `texts`, whatever the case and the accents. True for
/// an empty search.
public func settingMatches(_ query: String, in texts: [String]) -> Bool {
    query.split(whereSeparator: \.isWhitespace).allSatisfy { word in
        texts.contains { $0.localizedStandardContains(word) }
    }
}
