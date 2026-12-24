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
    static let papoMention = Color(dark: 0x2D2214, light: 0xFEF0DE)
    /// Something went wrong or is about to be lost; also behind white text.
    static let papoDanger = Color(dark: 0xD02D31, light: 0xD02D31)

    /// Behind white initials, one for each of `NameTile`'s colours.
    static let papoNames = [0x4675A4, 0x9D6044, 0x7168A3, 0x3B825F, 0x9F5B5C, 0x118186]
        .map { Color(dark: $0, light: $0) }

    private init(dark: Int, light: Int) {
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
