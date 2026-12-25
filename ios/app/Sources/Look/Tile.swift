//! A person's or server's picture as Papo draws it: a rounded square, with the initials until the
//! picture is there. The name beside it, or the button around it, says who that is.

import PapoFFI
import PapoModel
import SwiftUI

struct Tile: View {
    let name: String
    let size: CGFloat
    /// Whose picture it is, and the account that may see it. Without either, the initials stay.
    var picture: FfiMediaSource?
    var account: OpenAccount?
    /// Or the picture itself, as of a server that nobody is signed in to yet.
    var decoded: UIImage?

    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    @State private var loaded: (request: Pictures.Request, image: UIImage)?

    static func cornerRadius(ofSize size: CGFloat) -> CGFloat { size * 0.32 }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.cornerRadius(ofSize: size), style: .continuous)
    }

    private var request: Pictures.Request? {
        guard let picture, let account else { return nil }
        return Pictures.Request(
            account: account.id, source: picture,
            revision: account.pictureChanges.revision(of: picture),
            maxPixels: Int(size * scale))
    }

    var body: some View {
        initials
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .frame(width: size, height: size)
            .clipShape(shape)
            .accessibilityHidden(true)
            // Again once there is a connection: until then only a saved picture can be had.
            .task(id: Attempt(request: request, isOnline: account?.facts.connection == .online)) {
                await load()
            }
    }

    private struct Attempt: Equatable {
        let request: Pictures.Request?
        let isOnline: Bool
    }

    /// Never the picture of an earlier request: a row is used again for someone else.
    private var image: UIImage? {
        guard let request else { return decoded }
        return loaded?.request == request ? loaded?.image : model.pictures.decoded(request)
    }

    private var initials: some View {
        let tile = NameTile(name)
        return Text(verbatim: tile.initials)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.papoNames[tile.colour])
    }

    private func load() async {
        guard let request, let account, image == nil else { return }
        if let image = await model.pictures.picture(request, from: account.session) {
            loaded = (request, image)
        }
    }
}
