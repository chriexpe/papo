//! Servers: every saved server, and the way to another one. Holding a server lifts it, to move it
//! to another place in the list.

import SwiftUI

struct ServersScreen: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: ServerSheet?

    var body: some View {
        PlaceList {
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
        let servers = model.accounts.servers
        if !servers.isEmpty {
            SectionName(String(localized: "Your servers"))
        }
        ForEach(servers, id: \.id) { server in
            ServerRow(
                face: model.face(of: server), badge: model.badges[server.id],
                isShown: server.id == model.shown.server?.id, sheet: $sheet
            )
            .moveDisabled(servers.count == 1)
        }
        .onMove { places, destination in
            var order = servers.map(\.id)
            order.move(fromOffsets: places, toOffset: destination)
            model.arrangeServers(order)
        }
        AddServerRow { sheet = .addServer }
    }
}
