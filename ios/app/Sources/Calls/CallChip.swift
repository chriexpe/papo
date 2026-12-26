//! A few words over a picture of the call, on dark whatever is under it: whose it is, or what is wrong
//! with it.

import PapoFFI
import PapoModel
import SwiftUI

struct CallChip: View {
    let words: String
    var icon: String?
    var iconColour = Color.papoDangerText
    var colour = Color.white
    var isSmall = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(decorative: icon)
                    .resizable()
                    .frame(width: 14, height: 14)
                    .foregroundStyle(iconColour)
            }
            Text(verbatim: words).lineLimit(1)
        }
        .font(isSmall ? .caption2.weight(.medium) : .caption.weight(.medium))
        .foregroundStyle(colour)
        .padding(.horizontal, 8)
        .frame(minHeight: isSmall ? 20 : 24)
        .background(.black.opacity(0.55), in: .rect(cornerRadius: 8, style: .continuous))
    }
}

/// A button on a picture of the call, as dark as the words there.
struct CallChipButtonFace: View {
    let icon: String
    var turns = Angle.zero
    var isOn = false

    var body: some View {
        Image(decorative: icon)
            .resizable()
            .frame(width: 16, height: 16)
            .rotationEffect(turns)
            .foregroundStyle(isOn ? Color.papoOnTint : .white)
            .frame(width: 28, height: 28)
            .background(
                isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.black.opacity(0.55)),
                in: .rect(cornerRadius: 8, style: .continuous)
            )
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }
}

extension FfiTileKey {
    /// What the picture is called, which is that of `person`.
    func words(for person: FfiCallPerson) -> String {
        kind == .screen ? String(localized: "\(person.shownName)’s screen") : person.shownName
    }
}
