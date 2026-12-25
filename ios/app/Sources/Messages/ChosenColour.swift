//! Colours that people and apps chose, for a role or a link's card, brought to where they can be
//! read on a message. They can on `papoSidebar` too, which is no harder to read
//! on than the hardest of those.

import PapoFFI
import PapoModel
import SwiftUI

extension Color {
    /// As text.
    init(chosen colour: FfiRgb) {
        self.init(colour, contrast: 4.5)
    }

    /// As a line or another mark that has no words.
    init(chosenMark colour: FfiRgb) {
        self.init(colour, contrast: 3)
    }

    private init(_ colour: FfiRgb, contrast: Double) {
        self.init(
            dark: colour.readable(on: Self.behindMessages.dark, contrast: contrast).hex,
            light: colour.readable(on: Self.behindMessages.light, contrast: contrast).hex)
    }

    /// `papoContent`, `papoMention`, `papoEveryone` and `papoReply`.
    private static let behindMessages = (
        dark: [0x1F2226, 0x2D2214, 0x252232, 0x112929].map(FfiRgb.init(hex:)),
        light: [0xFFFFFF, 0xFEF0DE, 0xF3F0FE, 0xD8FAFA].map(FfiRgb.init(hex:))
    )
}

extension FfiRgb {
    fileprivate nonisolated init(hex: Int) {
        self.init(
            red: UInt8(hex >> 16 & 0xFF), green: UInt8(hex >> 8 & 0xFF), blue: UInt8(hex & 0xFF))
    }

    fileprivate var hex: Int { Int(red) << 16 | Int(green) << 8 | Int(blue) }
}
