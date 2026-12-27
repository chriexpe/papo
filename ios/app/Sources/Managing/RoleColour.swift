//! The colours that are offered for a role. A role can have any other too.

import PapoFFI
import SwiftUI

/// The same as in Papo's other apps.
enum RoleColour: UInt32, CaseIterable {
    case red = 0xE5484D
    case orange = 0xF76B15
    case yellow = 0xFFC53D
    case green = 0x46A758
    case teal = 0x12A594
    case blue = 0x0090FF
    case indigo = 0x3E63DD
    case purple = 0x8E4EC6
    case pink = 0xD6409F
    case grey = 0x8B8D98

    init?(_ colour: FfiRgb) {
        self.init(
            rawValue: UInt32(colour.red) << 16 | UInt32(colour.green) << 8 | UInt32(colour.blue))
    }

    var rgb: FfiRgb {
        FfiRgb(
            red: UInt8(rawValue >> 16 & 0xFF), green: UInt8(rawValue >> 8 & 0xFF),
            blue: UInt8(rawValue & 0xFF))
    }

    var name: String {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .teal: String(localized: "Teal")
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .grey: String(localized: "Grey")
        }
    }
}
