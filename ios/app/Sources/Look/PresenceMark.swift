//! Whether someone is there, as a mark on their picture: a disc, a crescent, a disc with a bar and a
//! ring. The shape alone tells them apart, the colour comes second.

import PapoFFI
import SwiftUI

extension View {
    /// Puts the mark on the lower right corner of a picture that is `side` high, with a gap around it
    /// where the ground shows. Nil, when nobody knows, leaves the picture as it is.
    ///
    /// The mark says nothing to VoiceOver: whoever shows it names it after the person.
    func presence(_ presence: FfiPresenceMark?, on side: CGFloat) -> some View {
        modifier(Marked(look: presence?.look, side: side))
    }
}

extension FfiPresenceMark {
    /// In the person's language; nil for one that this version does not know.
    var name: String? {
        switch self {
        case .available: String(localized: "Available")
        case .away: String(localized: "Away")
        case .busy: String(localized: "Busy")
        case .offline: String(localized: "Offline")
        case .unknown: nil
        }
    }

    fileprivate var look: (shape: String, colour: Color)? {
        switch self {
        case .available: ("presence-online", .papoAvailable)
        case .away: ("presence-away", .papoAway)
        case .busy: ("presence-busy", .papoBusy)
        case .offline: ("presence-offline", .papoMuted)
        case .unknown: nil
        }
    }
}

private struct Marked: ViewModifier {
    let look: (shape: String, colour: Color)?
    let side: CGFloat

    private static let gap: CGFloat = 2

    private var markSide: CGFloat { (side * 0.36).rounded() }

    func body(content: Content) -> some View {
        content
            .mask {
                Hole(diameter: look == nil ? 0 : markSide + 2 * Self.gap, overhang: 1 + Self.gap)
                    .fill(style: FillStyle(eoFill: true))
            }
            .overlay(alignment: .bottomTrailing) {
                if let look {
                    Image(decorative: look.shape)
                        .resizable()
                        .frame(width: markSide, height: markSide)
                        .foregroundStyle(look.colour)
                        .offset(x: 1, y: 1)
                }
            }
    }
}

/// Everything but a round hole, which reaches beyond the lower right corner.
private nonisolated struct Hole: Shape {
    let diameter: CGFloat
    let overhang: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        path.addEllipse(
            in: CGRect(
                x: rect.maxX + overhang - diameter, y: rect.maxY + overhang - diameter,
                width: diameter, height: diameter))
        return path
    }
}
