//! What the places share: a list that scrolls under the top pill, and how its rows look.

import PapoModel
import SwiftUI

struct PlaceScreen<Title: View, Content: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 8)
        }
        .placeBar { title }
    }
}

extension View {
    /// The top pill of a place, for the list that scrolls under it.
    func placeBar(
        showsCall: Bool = true, @ViewBuilder title: () -> some View
    ) -> some View {
        safeAreaBar(edge: .top) { TopPill(showsCall: showsCall) { title() } }
            .movesWithCall()
            .screenGround(.sidebar)
            .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

/// What the top pill says in a place that belongs to no server.
struct PlaceName: View {
    let name: LocalizedStringKey

    init(_ name: LocalizedStringKey) { self.name = name }

    var body: some View {
        Text(name)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SectionName: View {
    let name: String

    init(_ name: String) { self.name = name }

    var body: some View {
        Text(name)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.papoMuted)
            .padding(.horizontal, 12)
            .padding(.top, 20)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A picture, two lines and a mark at the end: a channel, a person or a server. `name` and `line`
/// come from the server, never from the app.
struct Row<Lead: View, Mark: View>: View {
    let name: String
    var line = ""
    var unread = false
    /// The name's.
    var colour = Color.primary
    @ViewBuilder let lead: Lead
    @ViewBuilder let mark: Mark

    var body: some View {
        HStack(spacing: 12) {
            lead
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name)
                    .fontWeight(unread ? .bold : .medium)
                    .foregroundStyle(colour)
                    .lineLimit(1)
                if !line.isEmpty {
                    Text(verbatim: line)
                        .font(.subheadline)
                        .foregroundStyle(Color.papoMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            mark
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }
}

/// A mention count, else a dot for anything unread, else the way in.
struct UnreadMark: View {
    /// What the number is of, for VoiceOver.
    enum Counted {
        case mentions
        /// Of a direct conversation, where every message is for the person.
        case messages
    }

    let badge: UnreadBadge
    var counts = Counted.mentions

    var body: some View {
        if let count = badge.count {
            Text(verbatim: count)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(minWidth: 21, minHeight: 21)
                .background(Color.papoDanger, in: .capsule)
                .accessibilityLabel(spoken)
        } else if badge.hasUnread {
            Circle().fill(.tint).frame(width: 9, height: 9).accessibilityLabel("Unread")
        } else {
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.papoMuted)
                .accessibilityHidden(true)
        }
    }

    private var spoken: LocalizedStringKey {
        switch counts {
        case .mentions:
            badge.mayBeMore
                ? "At least \(badge.mentions) mentions" : "\(badge.mentions) mentions"
        case .messages:
            badge.mayBeMore
                ? "At least \(badge.mentions) unread messages"
                : "\(badge.mentions) unread messages"
        }
    }
}
