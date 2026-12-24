//! Direct, Activity and Servers, as rows of sample people and servers.

import SwiftUI

struct DirectScreen: View {
    @State private var query = ""

    var body: some View {
        PlaceScreen {
            PlaceTitle(name: "Direct", icon: "new-message", tool: "New message")
        } content: {
            SearchField(prompt: "Search names or servers", text: $query)
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            row(.ines, on: Server.all[0], unread: true)
            row(.tomas, on: Server.all[1])
            row(.priya, on: Server.all[0])
        }
    }

    private func row(_ person: Person, on server: Server, unread: Bool = false) -> some View {
        Row(name: person.name, line: server.name, unread: unread) {
            Picture(person, size: 44)
        } mark: {
            UnreadMark(unread: unread)
        }
    }
}

struct ActivityScreen: View {
    var body: some View {
        PlaceScreen {
            PlaceTitle(name: "Activity", icon: "check-all", tool: "Mark all as read")
        } content: {
            SectionName("Today")
            row(.mara, "in #tonight · Night Kitchen", "@Rowan can you bring the big pot?", "17:53")
            row(.ines, "direct message · Night Kitchen", "Are you driving or walking?", "17:30")
            SectionName("22 December 2026")
            row(
                .tomas, "in #photos · Night Kitchen", "That tart did not survive.", "23:02",
                unread: false)
        }
    }

    private func row(
        _ person: Person, _ place: String, _ text: String, _ time: String, unread: Bool = true
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Picture(person, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(person.name).fontWeight(.semibold)
                Text(place).font(.subheadline).foregroundStyle(Color.papoMuted)
                Text(text).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Text(time).font(.footnote).foregroundStyle(Color.papoMuted)
                if unread { UnreadMark(unread: true) }
            }
        }
        .padding(12)
        .background(
            unread ? Color.papoSelected : .clear, in: .rect(cornerRadius: 14, style: .continuous)
        )
        .contentShape(.rect)
        .contextMenu {
            if unread {
                Button("Mark notification as read", image: "check") {}
                    .tint(.primary)
            }
        }
        .padding(.bottom, 2)
    }
}

struct ServersScreen: View {
    @Environment(LookModel.self) private var model

    var body: some View {
        PlaceScreen {
            ServerTitle()
        } content: {
            SectionName("Your servers")
            ForEach(Server.all) { server in
                Row(name: server.name, line: server.people) {
                    Picture(server, size: 44)
                } mark: {
                    MenuButton(
                        name: "Server options for \(server.name)",
                        menu: { .server(server, in: model) }
                    ) {
                        Image("more").frame(width: 44, height: 44)
                    }
                }
                .frame(minHeight: 68)
                .background(
                    server.id == Server.all[0].id ? Color.papoSelected : .papoContent,
                    in: .rect(cornerRadius: 18, style: .continuous)
                )
                .padding(.bottom, 2)
            }
        }
    }
}
