//! Whose form this is: the server's picture, name and address above its sign-in.

import PapoFFI
import PapoModel
import SwiftUI

struct ServerHeader: View {
    let signIn: SignIn

    @Environment(\.displayScale) private var scale
    @State private var picture: UIImage?

    private let pictureSize: CGFloat = 56

    var body: some View {
        VStack(spacing: 8) {
            Tile(name: signIn.serverName, size: pictureSize, decoded: picture)
            Text(verbatim: signIn.serverName)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if signIn.serverName != signIn.server.shortAddress {
                Text(verbatim: signIn.server.shortAddress)
                    .font(.footnote)
                    .foregroundStyle(Color.papoMuted)
            }
            if let notice = signIn.notice {
                FeedbackLineView(line: FeedbackLine(notice), identifier: "notice")
            }
        }
        .multilineTextAlignment(.center)
        .task(id: signIn.identity?.icon) {
            picture = await Pictures.decode(
                signIn.identity?.icon?.bytes, maxPixels: Int(pictureSize * scale))
        }
    }
}
