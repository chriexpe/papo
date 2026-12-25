//! One saved server in Servers, and the row that adds another.

import PapoModel
import SwiftUI

struct ServerRow: View {
    let face: ServerFace
    let badge: UnreadBadge
    /// Whether it is the one that Chats shows.
    let isShown: Bool
    @Binding var sheet: ServerSheet?

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        HStack(spacing: 0) {
            Button {
                model.show(serverId: face.server.id)
            } label: {
                Row(name: face.name, line: face.line, unread: badge.hasUnread) {
                    face.tile(size: 44)
                } mark: {
                    if badge.hasUnread { UnreadMark(badge: badge) }
                }
                .frame(minHeight: 68)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isShown ? .isSelected : [])
            .accessibilityIdentifier("server-row")
            .accessibilityActions {
                ForEach(model.steps(of: face.server), id: \.self) { step in
                    Button(step.name) { move(step) }
                }
            }
            MenuButton(
                name: String(localized: "\(face.name), this server’s options"),
                identifier: "server-more",
                menu: { .server(face, in: model, move: move) { sheet = $0 } }
            ) {
                Image("more").frame(width: 44, height: 44)
            }
            .padding(.trailing, 12)
        }
        .background(isShown ? Color.papoSelected : .papoContent, in: Self.shape)
        .contentShape(.dragPreview, Self.shape)
        .padding(.bottom, 2)
    }

    private func move(_ step: ServerStep) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            model.move(face.server, step)
        }
    }
}

struct AddServerRow: View {
    let add: () -> Void

    var body: some View {
        Button(action: add) {
            Row(name: String(localized: "Add server")) {
                Image(decorative: "plus")
                    .foregroundStyle(Color.papoMuted)
                    .frame(width: 44, height: 44)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                Color.papoMuted, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
            } mark: {
            }
            .frame(minHeight: 68)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("add-server")
    }
}
