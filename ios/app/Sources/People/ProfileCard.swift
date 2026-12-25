//! The top of a profile: the picture with its presence, the names and the status, under the banner of
//! someone who has one.

import PapoFFI
import PapoModel
import SwiftUI

struct ProfileCard: View {
    let userId: String
    /// Nil until it was read. The rest of the card is known before.
    let facts: FfiProfileItem?
    let account: OpenAccount
    /// Whether a tap leads to where it is changed, which a pencil then says.
    var isEditable = false

    static let cornerRadius: CGFloat = 18

    private static let pictureSide: CGFloat = 64

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        Group {
            if let banner = facts?.bannerMedia {
                VStack(alignment: .leading, spacing: 0) {
                    ProfileBanner(mediaId: banner, account: account)
                    VStack(alignment: .leading, spacing: 10) {
                        // Half of it hangs over the banner.
                        picture
                            .background { rim }
                            .padding(.top, -Self.pictureSide / 2)
                        wordsAndPencil
                    }
                    .padding([.horizontal, .bottom], 14)
                }
            } else {
                HStack(spacing: 14) {
                    picture
                    wordsAndPencil
                }
                .padding(14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.papoRow)
        .clipShape(shape)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profile")
    }

    private var member: FfiListedMember? { account.facts.roster[userId] }

    private var picture: some View {
        Tile(
            name: account.people.shownName(of: userId), size: Self.pictureSide,
            picture: .userAvatar(user: userId), account: account
        )
        .presence(member?.presence, on: Self.pictureSide)
    }

    /// Keeps the picture apart from a banner of the same colours.
    private var rim: some View {
        let radius = Tile.cornerRadius(ofSize: Self.pictureSide) + 3
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.papoRow)
            .padding(-3)
    }

    private var wordsAndPencil: some View {
        HStack(spacing: 8) {
            words
            if isEditable {
                Spacer(minLength: 0)
                Image(decorative: "edit").foregroundStyle(Color.papoMuted)
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: account.people.shownName(of: userId))
                .font(.title3.weight(.semibold))
            if !handle.isEmpty {
                Text(verbatim: handle).font(.subheadline).foregroundStyle(Color.papoMuted)
            }
            if let status = shownStatus(heard: member, read: facts) {
                Text(verbatim: status)
                    .font(.subheadline)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.papoMuted.opacity(0.4))
                    }
                    .padding(.top, 6)
            }
        }
    }

    /// "@lia · Away". Without the presence while nobody knows it.
    private var handle: String {
        let username = account.people[userId]?.username.map { "@" + $0 }
        return [username, member?.presence?.name].compactMap(\.self).joined(separator: " · ")
    }
}

/// Three times as wide as it is high, also until the picture is there.
private struct ProfileBanner: View {
    let mediaId: String
    let account: OpenAccount

    @Environment(\.displayScale) private var scale

    /// The width of the largest iPhone, in points: the panel is hardly narrower.
    private static let width: CGFloat = 440

    var body: some View {
        let source = FfiMediaSource.blob(mediaId: mediaId)
        let request = Pictures.Request(
            account: account.id, source: source,
            revision: account.pictureChanges.revision(of: source),
            maxPixels: Int(Self.width * scale))
        Color.papoTile
            .aspectRatio(3, contentMode: .fit)
            .overlay {
                LoadedPicture(requests: [request], account: account) { phase in
                    if case .shown(let image) = phase {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}
