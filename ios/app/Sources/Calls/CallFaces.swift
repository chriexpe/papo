//! The people of a call as their pictures: the ring around those who talk, and the marks of what they
//! turned off or show.

import PapoFFI
import PapoModel
import SwiftUI

/// Hidden from VoiceOver: whatever it is in says who that is, and `FfiCallPerson.spoken` how.
struct CallFace: View {
    let person: FfiCallPerson
    let size: CGFloat
    /// Nil while the account is not open.
    let account: OpenAccount?

    /// Between the picture and the ring, which is as wide.
    static let gap: CGFloat = 2

    var body: some View {
        let away = Self.gap * 2
        Tile(
            name: person.nameOfPicture, size: size, picture: .userAvatar(user: person.userId),
            account: account
        )
        .overlay {
            if person.isTalking {
                RoundedRectangle(
                    cornerRadius: Tile.cornerRadius(ofSize: size) + away, style: .continuous
                )
                .strokeBorder(Color.papoAvailable, lineWidth: Self.gap)
                .padding(-away)
            }
        }
    }
}

/// Up to `most` of those who talk or did a moment ago, their rings side by side.
struct CallTalkers: View {
    let people: [FfiCallPerson]
    let most: Int
    let size: CGFloat
    let account: OpenAccount?

    var body: some View {
        HStack(spacing: CallFace.gap * 3) {
            ForEach(people.prefix(most), id: \.userId) { person in
                CallFace(person: person, size: size, account: account)
            }
        }
        .padding(.horizontal, CallFace.gap * 2)
    }
}

/// What somebody shows and what they turned off, at the end of their row.
struct CallMarks: View {
    let person: FfiCallPerson

    var body: some View {
        HStack(spacing: 8) {
            if person.sharesScreen { mark("screen-share", .papoMuted) }
            if person.showsCamera { mark("camera", .papoMuted) }
            if let off = person.audio.offIcon { mark(off, .papoDangerText) }
        }
    }

    private func mark(_ icon: String, _ colour: Color) -> some View {
        Image(decorative: icon).resizable().frame(width: 16, height: 16).foregroundStyle(colour)
    }
}

extension FfiPersonAudio {
    /// Nil for somebody who can be heard.
    var offIcon: String? {
        switch self {
        case .heard: nil
        case .micOff: "mic-off"
        case .soundOff: "volume-off"
        }
    }
}
