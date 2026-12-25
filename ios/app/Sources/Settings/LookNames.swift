//! What the choices about Papo's look are called.

import Foundation
import PapoFFI
import PapoModel

extension FfiTheme {
    var name: String {
        switch self {
        case .oled: String(localized: "OLED")
        case .graphite: String(localized: "Graphite")
        case .light: String(localized: "Light")
        case .softLight: String(localized: "Soft light")
        }
    }
}

extension FfiAccent {
    var name: String {
        switch self {
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        case .teal: String(localized: "Teal")
        case .green: String(localized: "Green")
        case .pink: String(localized: "Pink")
        case .orange: String(localized: "Orange")
        }
    }
}

extension FfiBackgroundPreset {
    var name: String {
        switch self {
        case .neutral: String(localized: "Neutral")
        case .ink: String(localized: "Ink")
        case .slate: String(localized: "Slate")
        case .moss: String(localized: "Moss")
        case .teal: String(localized: "Teal")
        case .plum: String(localized: "Plum")
        case .rose: String(localized: "Rose")
        case .ember: String(localized: "Ember")
        case .sand: String(localized: "Sand")
        case .dusk: String(localized: "Dusk")
        case .lagoon: String(localized: "Lagoon")
        case .aurora: String(localized: "Aurora")
        case .sunset: String(localized: "Sunset")
        case .forest: String(localized: "Forest")
        case .monoBlue: String(localized: "Mono blue")
        case .monoGreen: String(localized: "Mono green")
        }
    }
}

extension FfiBackground {
    /// Of the ready-made one that it is.
    var name: String { matchingPreset(background: self)?.name ?? String(localized: "Custom") }
}

extension MessageLook.Spacing {
    var name: String {
        switch self {
        case .compact: String(localized: "Compact")
        case .normal: String(localized: "Normal")
        case .comfortable: String(localized: "Comfortable")
        case .extraCompact: String(localized: "Extra compact")
        }
    }
}
