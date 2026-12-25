//! Who wrote the messages of a group, and when the first of them was sent.

import PapoModel
import SwiftUI

struct MessageHeading: View {
    let author: MessageAuthor
    let sentAt: Date?
    let isEdited: Bool
    var showsDay = false
    /// Nil where the name leads nowhere.
    var openPerson: ((_ userId: String) -> Void)?

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Very large text leaves no room for a name and a time beside each other.
        let layout =
            textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                name
                if author.isApp { AppBadge() }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let sentAt, showsTime {
                    Text(sentAt, format: showsDay ? .messageDay : .messageTime)
                }
                if isEdited { Text("edited") }
            }
            .font(.caption)
            .foregroundStyle(Color.papoMuted)
            // Very large, a day with its time is wider than any iPhone.
            .fixedSize(horizontal: !textSize.isAccessibilitySize, vertical: true)
        }
        // Combined, iOS 26 leaves the button out, and with it the name.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityAddTraits(opensPerson == nil ? .isHeader : [.isHeader, .isButton])
        .accessibilityAction { opensPerson?() }
        .accessibilityIdentifier("author")
    }

    private var spoken: String {
        [
            author.shownName,
            author.isApp ? String(localized: "APP") : nil,
            showsTime ? sentAt?.formatted(showsDay ? .messageDay : .messageTime) : nil,
            isEdited ? String(localized: "edited") : nil,
        ].compactMap(\.self).joined(separator: ", ")
    }

    /// Where the day is said, the message is away from the conversation that would show when it was.
    private var showsTime: Bool { showsDay || Look.drawn.messages.showsTimes }

    private var opensPerson: (() -> Void)? {
        guard let openPerson, let person = author.personId else { return nil }
        return { openPerson(person) }
    }

    @ViewBuilder private var name: some View {
        let name = Text(verbatim: author.shownName)
            .fontWeight(.semibold)
            .foregroundStyle(author.colour.map(Color.init(chosen:)) ?? .primary)
            .lineLimit(1)
        if let opensPerson {
            Button(action: opensPerson) { name.contentShape(.rect.inset(by: -8)) }
                .buttonStyle(.plain)
        } else {
            name
        }
    }
}

/// Under the text of a message that goes on in a group, whose heading speaks for another one.
struct EditedLine: View {
    let sentAt: Date?

    var body: some View {
        HStack(spacing: 4) {
            Text("edited")
            if let sentAt, Look.drawn.messages.showsTimes {
                Text(verbatim: "·").accessibilityHidden(true)
                Text(sentAt, format: .messageTime)
            }
        }
        .font(.caption)
        .foregroundStyle(Color.papoMuted)
        .accessibilityElement(children: .combine)
    }
}

private struct AppBadge: View {
    var body: some View {
        Text("APP")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.papoMuted)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color.papoTile, in: .rect(cornerRadius: 5, style: .continuous))
            .fixedSize()
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// As the device writes the time of day, with 12 or 24 hours.
    static var messageTime: Date.FormatStyle { .dateTime.hour().minute() }

    /// With the day before it.
    static var messageDay: Date.FormatStyle {
        .dateTime.day().month(.abbreviated).year().hour().minute()
    }
}
