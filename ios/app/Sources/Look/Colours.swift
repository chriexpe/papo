//! Papo's colours by their names: those of the look that is drawn now, and a few that stay the same in
//! every look.

import PapoFFI
import SwiftUI

extension Color {
    /// The screens that list conversations. For a whole screen there is `ScreenGround`.
    static var papoSidebar: Color { Look.drawn.colours.sidebar[0] }
    static var papoContent: Color { Look.drawn.colours.content }
    static var papoRow: Color { Look.drawn.colours.row }
    static var papoTile: Color { Look.drawn.colours.tile }
    /// Behind a field or a group of rows that can stand in a panel. The colours of the look are made for
    /// the ground of a screen, and in the dark a tile has nearly the grey of a panel's glass. This one
    /// lets through what is behind it.
    static let papoField = Color(uiColor: .tertiarySystemFill)
    static var papoMuted: Color { Look.drawn.colours.muted }
    static var papoLink: Color { Look.drawn.colours.link }
    static var papoSelected: Color { Look.drawn.colours.selected }
    /// Behind a message that concerns you: it names you, names everyone, or answers you.
    static var papoMention: Color { Look.drawn.colours.mention }
    static var papoEveryone: Color { Look.drawn.colours.everyone }
    static var papoReply: Color { Look.drawn.colours.reply }
    /// Text on a button that is filled with the tint.
    static var papoOnTint: Color { Look.drawn.colours.onLink }

    /// One line of feedback: what went wrong, what to be careful about, what is as it should be.
    static var papoDangerText: Color { Look.drawn.colours.dangerText }
    static var papoWarningText: Color { Look.drawn.colours.warningText }
    static var papoSuccessText: Color { Look.drawn.colours.successText }

    /// Someone's presence. Offline is `papoMuted`.
    static var papoAvailable: Color { Look.drawn.colours.available }
    static var papoAway: Color { Look.drawn.colours.away }
    static var papoBusy: Color { Look.drawn.colours.busy }

    /// The buttons behind a row that is swiped, on which iOS writes in white.
    static var papoSwipedRead: Color { Look.drawn.colours.accentFill }
    static let papoSwipedMute = Color(hex: 0x6A6F77)
    /// Something is about to be lost; behind white text.
    static let papoDanger = Color(hex: 0xD02D31)
    /// Behind white initials, one for each of `NameTile`'s colours.
    static let papoNames = [0x4675A4, 0x9D6044, 0x7168A3, 0x3B825F, 0x9F5B5C, 0x118186]
        .map { Color(hex: $0) }

    /// A colour that a role has, as a name in it is drawn.
    init(chosen colour: FfiRgb) { self = Look.drawn.colours.name(colour) }

    /// A colour that somebody gave a line, or another mark that has no words.
    init(chosenMark colour: FfiRgb) { self = Look.drawn.colours.mark(colour) }

    init(_ colour: FfiRgb) {
        self.init(uiColor: UIColor(colour))
    }

    init(dark: FfiRgb, light: FfiRgb) {
        let (dark, light) = (UIColor(dark), UIColor(light))
        self.init(
            uiColor: UIColor { @Sendable traits in
                traits.userInterfaceStyle == .dark ? dark : light
            })
    }

    private init(hex: Int) {
        self.init(
            FfiRgb(
                red: UInt8(hex >> 16 & 0xFF), green: UInt8(hex >> 8 & 0xFF),
                blue: UInt8(hex & 0xFF)))
    }
}

extension UIColor {
    fileprivate convenience init(_ colour: FfiRgb) {
        self.init(
            red: CGFloat(colour.red) / 255, green: CGFloat(colour.green) / 255,
            blue: CGFloat(colour.blue) / 255, alpha: 1)
    }
}
