//! The server that shows, as the title of Chats and Servers. A tap opens what can be done with it. At
//! its end is the picture of whoever is signed in there.

import SwiftUI

struct ServerTitle: View {
    let face: ServerFace
    @Binding var sheet: ServerSheet?

    @Environment(AppModel.self) private var model

    var body: some View {
        let known = [face.name, face.people].compactMap(\.self).joined(separator: ", ")
        HStack(spacing: 0) {
            options(known)
            if let account = face.account { OwnPicture(account: account) }
        }
        .padding(.trailing, face.account == nil ? 9 : 5)
    }

    private func options(_ known: String) -> some View {
        MenuButton(
            name: String(localized: "\(known), this server’s options"),
            identifier: "server-options", past: .bottom,
            menu: { .server(face, in: model) { sheet = $0 } }
        ) {
            HStack(spacing: 10) {
                face.tile(size: 36)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 2) {
                        Text(verbatim: face.name).font(.headline).lineLimit(1)
                        Image("chevron-down")
                            .foregroundStyle(Color.papoMuted)
                            .imageScale(.small)
                    }
                    if let people = face.people {
                        Text(verbatim: people).font(.caption).foregroundStyle(Color.papoMuted)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
        }
        .padding(.leading, 9)
    }
}
