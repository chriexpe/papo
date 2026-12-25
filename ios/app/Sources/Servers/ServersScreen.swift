//! Servers: every saved server, and the way to another one.

import SwiftUI

struct ServersScreen: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: ServerSheet?

    var body: some View {
        PlaceScreen {
            if let server = model.shown.server {
                ServerTitle(face: model.face(of: server), sheet: $sheet)
            } else {
                PlaceName("Servers")
            }
        } content: {
            // Until then an empty list means nothing.
            if model.accounts.isLoaded { servers }
        }
        .serverSheet($sheet)
    }

    @ViewBuilder private var servers: some View {
        if !model.accounts.servers.isEmpty {
            SectionName(String(localized: "Your servers"))
        }
        ForEach(model.accounts.servers, id: \.id) { server in
            ServerRow(
                face: model.face(of: server), badge: model.badges[server.id],
                isShown: server.id == model.shown.server?.id, sheet: $sheet)
        }
        AddServerRow { sheet = .addServer }
    }
}
