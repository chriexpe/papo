//! Papo's top pill in Apple's glass: a title row, and the running call as its second row.

import SwiftUI

/// One glass surface for a title and the call. It grows for the call and for the call's actions, and
/// its corner stays that of a pill with one row.
struct TopPill<Title: View>: View {
    @Environment(LookModel.self) private var model
    /// The call is folded into the title row, so the second row is gone.
    var folded = false
    @ViewBuilder let title: Title

    private let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            title
                .frame(maxWidth: .infinity, minHeight: 54)
            if model.call != .none, !folded {
                CallRow()
                    .transition(.blurReplace)
            }
        }
        .clipShape(shape)
        .glassEffect(.regular, in: shape)
        .menusOpenPastThis()
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.bouncy(duration: 0.45), value: model.call)
        .animation(.bouncy(duration: 0.45), value: model.callActionsShown)
        .animation(.bouncy(duration: 0.45), value: folded)
    }
}

/// What scrolls past a pill that lies over a list fades behind the clock. iOS does this only for a
/// pill that is inside a safe area bar.
struct TopFade: View {
    let colour: Color

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: colour.opacity(0.82), location: 0),
                .init(color: colour.opacity(0.8), location: 0.55),
                .init(color: colour.opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
        // Down to the bottom of the title row.
        .frame(height: 118)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The title of Chats and Servers: the server on the left, you on the right.
struct ServerTitle: View {
    @Environment(LookModel.self) private var model

    var body: some View {
        let server = Server.all[0]
        HStack(spacing: 10) {
            MenuButton(
                name: "Server options for \(server.name)", identifier: "server-options",
                past: .bottom, menu: { .server(server, in: model) }
            ) {
                HStack(spacing: 10) {
                    Picture(server, size: 36)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 2) {
                            Text(server.name).font(.headline)
                            Image("chevron-down")
                                .foregroundStyle(Color.papoMuted)
                                .imageScale(.small)
                        }
                        Text(server.people).font(.caption).foregroundStyle(Color.papoMuted)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
            }
            Button {
                model.open(.you)
            } label: {
                Picture(.rowan, size: 36, presence: model.presence)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("You")
        }
        .padding(.horizontal, 9)
    }
}

/// The title of a place that names itself, with its one tool.
struct PlaceTitle: View {
    let name: LocalizedStringKey
    let icon: String
    let tool: LocalizedStringKey

    var body: some View {
        HStack {
            Text(name).font(.headline)
            Spacer()
            IconButton(icon, tool)
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
    }
}
