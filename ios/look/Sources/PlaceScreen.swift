//! What the four places share: a list that scrolls under the top pill, and how its rows look.

import SwiftUI

struct PlaceScreen<Title: View, Content: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 8)
        }
        .background(Color.papoSidebar)
        .safeAreaBar(edge: .top) { TopPill { title } }
        .toolbarVisibility(.hidden, for: .navigationBar)
    }
}

/// The first thing in a list that can be searched.
struct SearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image("search").foregroundStyle(Color.papoMuted)
            TextField(prompt, text: $text)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(Color.papoTile.opacity(0.6), in: .capsule)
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
    }
}

/// A picture, two lines and a mark at the end: a channel, a person, a server or a notification.
struct Row<Lead: View, Mark: View>: View {
    let name: String
    var line = ""
    var unread = false
    @ViewBuilder let lead: Lead
    @ViewBuilder let mark: Mark

    var body: some View {
        HStack(spacing: 12) {
            lead
            VStack(alignment: .leading, spacing: 0) {
                Text(name).fontWeight(unread ? .bold : .medium).lineLimit(1)
                if !line.isEmpty {
                    Text(line).font(.subheadline).foregroundStyle(Color.papoMuted).lineLimit(1)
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
    var mentions = 0
    var unread = false

    var body: some View {
        if mentions > 0 {
            Text("\(mentions)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .frame(minWidth: 21, minHeight: 21)
                .background(Color.papoLeave, in: .capsule)
        } else if unread {
            Circle().fill(.tint).frame(width: 9, height: 9).accessibilityLabel("Unread")
        } else {
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.papoMuted)
                .accessibilityHidden(true)
        }
    }
}
