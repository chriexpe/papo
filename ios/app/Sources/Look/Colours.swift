//! Papo's Graphite and Light colours. The system's appearance chooses between them.

import SwiftUI

extension Color {
    static let papoSidebar = Color(dark: 0x1A1D20, light: 0xF4F6F9)
    static let papoContent = Color(dark: 0x1F2226, light: 0xFFFFFF)
    static let papoRow = Color(dark: 0x22262A, light: 0xFFFFFF)
    static let papoTile = Color(dark: 0x2B2F34, light: 0xE9EDF2)
    static let papoMuted = Color(dark: 0xA0A2A5, light: 0x5F6266)
    static let papoLink = Color(dark: 0x7CB7FF, light: 0x1060BE)
    static let papoSelected = Color(dark: 0x222A35, light: 0xDEEBFB)
    /// Behind a message that concerns you: it names you, names everyone, or answers you.
    static let papoMention = Color(dark: 0x2D2214, light: 0xFEF0DE)
    static let papoEveryone = Color(dark: 0x252232, light: 0xF3F0FE)
    static let papoReply = Color(dark: 0x112929, light: 0xD8FAFA)
    /// Something went wrong or is about to be lost; also behind white text.
    static let papoDanger = Color(dark: 0xD02D31, light: 0xD02D31)
    /// The buttons behind a row that is swiped, on which iOS writes in white.
    static let papoSwipedRead = Color(dark: 0x1270D9, light: 0x1270D9)
    static let papoSwipedMute = Color(dark: 0x6A6F77, light: 0x6A6F77)
    /// Text on a button that is filled with the tint.
    static let papoOnTint = Color(dark: 0x000000, light: 0xFFFFFF)

    /// One line of feedback: what went wrong, what to be careful about, what is as it should be.
    static let papoDangerText = Color(dark: 0xE88F87, light: 0x9F4D48)
    static let papoWarningText = Color(dark: 0xE3BE80, light: 0x865725)
    static let papoSuccessText = Color(dark: 0x87C293, light: 0x397247)

    /// Someone's presence. Offline is `papoMuted`.
    static let papoAvailable = Color(dark: 0x3FC168, light: 0x00913B)
    static let papoAway = Color(dark: 0xE7AC2A, light: 0xA97100)
    static let papoBusy = Color(dark: 0xF4514F, light: 0xDE3B3D)

    /// Behind white initials, one for each of `NameTile`'s colours.
    static let papoNames = [0x4675A4, 0x9D6044, 0x7168A3, 0x3B825F, 0x9F5B5C, 0x118186]
        .map { Color(dark: $0, light: $0) }

    init(dark: Int, light: Int) {
        self.init(
            uiColor: UIColor { @Sendable traits in
                let hex = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(
                    red: CGFloat(hex >> 16 & 0xFF) / 255,
                    green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: 1)
            })
    }
}

extension View {
    /// The colour of a whole screen. It goes on behind the keyboard, whose round corners show it.
    func screenColour(_ colour: Color) -> some View {
        background { colour.ignoresSafeArea() }
    }
}
