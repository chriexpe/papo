//! A message away from its conversation, to look at: nothing in it can be tapped, and VoiceOver reads
//! it as one. What is around it says what it is there for.

import PapoModel
import SwiftUI

struct LoneMessage: View {
    let message: MessageRow
    let account: OpenAccount
    /// Where nothing else says on which day it was sent.
    var showsDay = false

    var body: some View {
        MessageRowView(
            row: message, continuesGroup: false, account: account, actions: nil, showsDay: showsDay
        )
        .environment(\.playsVideos, false)
        .padding(.vertical, 6)
        // A panel centres its own words, and so does a button.
        .multilineTextAlignment(.leading)
        .tint(.papoLink)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }

    private var spoken: String {
        let author = account.people.author(of: message).shownName
        let day = showsDay ? message.sentAt?.formatted(.messageDay) : nil
        let words = message.snippet?.words(among: account.people)
        return [author, day, words].compactMap(\.self).joined(separator: ", ")
    }
}
