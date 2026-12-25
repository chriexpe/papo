//! A few messages that show what the settings of the look do. They are drawn as those of a conversation
//! are, and nobody wrote them.

import PapoModel
import SwiftUI

struct SampleConversation: View {
    var body: some View {
        VStack(spacing: 0) {
            SampleMessage(
                author: "Bia",
                words: Text("I prefer having more space between messages. Can I change just mine?"),
                isFirst: true)
            SampleMessage(author: "Nando", words: Text("Of course."))
            SampleMessage(
                author: "Nando", words: Text("That’s the whole point."),
                continuesGroup: Look.drawn.messages.groupsMessages)
            SampleMessage(
                author: "Bia", words: Text("\(Text("@you").asMention), have you seen this?"),
                highlight: .mention)
        }
        .padding(.vertical, 12)
        .background(Color.papoContent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A sample conversation")
        .accessibilityIdentifier("sample")
    }
}

struct SampleMessage: View {
    let author: String
    let words: Text
    var highlight: MessageRow.Highlight?
    var continuesGroup = false
    var isFirst = false

    var body: some View {
        MessageRowShape(continuesGroup: continuesGroup, highlight: highlight, isAlone: isFirst) {
            Tile(name: author, size: 44)
        } words: {
            if !continuesGroup {
                MessageHeading(
                    author: MessageAuthor(sample: author), sentAt: Self.time, isEdited: false)
            }
            words.fixedSize(horizontal: false, vertical: true)
        }
        .allowsHitTesting(false)
    }

    /// Two minutes past two in the afternoon, wherever the iPhone is.
    private static let time = Calendar.current.date(
        bySettingHour: 14, minute: 2, second: 0, of: .now)
}

extension Text {
    /// A name as `RunText` draws one that a message mentions.
    var asMention: Text { bold().foregroundStyle(Color.papoLink) }
}
