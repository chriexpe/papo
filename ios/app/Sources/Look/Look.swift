//! How Papo is drawn now: its colours, which follow from what the person chose and which the SDK finds
//! so that text stays readable on each, and the layout of messages. A view that uses one of them draws
//! itself again when it changes.

import PapoFFI
import PapoModel
import SwiftUI

@Observable
final class Look {
    /// One for the whole app, as its colours are used in every view.
    static let drawn = Look()

    private(set) var colours: LookColours
    /// Light or dark where a theme is chosen, nil where the iPhone decides.
    private(set) var scheme: ColorScheme?
    private(set) var messages = MessageLook()

    private init() {
        colours = LookColours(Appearance())
    }

    func draw(_ appearance: Appearance) {
        colours = LookColours(appearance)
        scheme = appearance.theme.map { $0.isDark ? .dark : .light }
    }

    func draw(_ messages: MessageLook) {
        self.messages = messages
    }
}

/// Every colour that follows from an `Appearance`. Each is two in one: the iPhone's own light or dark,
/// or the one that a theme asks for, chooses between them.
final class LookColours {
    /// The screens that list conversations and settings, from top to bottom.
    let sidebar: [Color]
    let content: Color
    let row: Color
    let tile: Color
    let selected: Color
    let mention: Color
    let everyone: Color
    let reply: Color
    let muted: Color
    let link: Color
    let onLink: Color
    let accentFill: Color
    let dangerText: Color
    let warningText: Color
    let successText: Color
    let available: Color
    let away: Color
    let busy: Color

    private let dark: FfiPhoneLook
    private let light: FfiPhoneLook
    /// Finding one takes many small steps, and a list asks for the same few with every row.
    private var names: [FfiRgb: Color] = [:]
    private var marks: [FfiRgb: Color] = [:]

    init(_ appearance: Appearance) {
        dark = FfiPhoneLook(choice: appearance.choice(inTheDark: true))
        light = FfiPhoneLook(choice: appearance.choice(inTheDark: false))
        let (night, day) = (dark.palette(), light.palette())
        func both(_ colour: KeyPath<FfiPhonePalette, FfiRgb>) -> Color {
            Color(dark: night[keyPath: colour], light: day[keyPath: colour])
        }
        // Both have as many as the background has colours.
        sidebar = zip(night.sidebar, day.sidebar).map { Color(dark: $0, light: $1) }
        content = both(\.content)
        row = both(\.row)
        tile = both(\.tile)
        selected = both(\.selected)
        mention = both(\.highlightMention)
        everyone = both(\.highlightEveryone)
        reply = both(\.highlightReply)
        muted = both(\.muted)
        link = both(\.link)
        onLink = both(\.onLink)
        accentFill = both(\.accentFill)
        dangerText = both(\.dangerText)
        warningText = both(\.warningText)
        successText = both(\.successText)
        available = both(\.available)
        away = both(\.away)
        busy = both(\.busy)
    }

    /// Of a name whose role has the colour `role`.
    func name(_ role: FfiRgb) -> Color {
        if let known = names[role] { return known }
        let colour = Color(dark: dark.name(role: role), light: light.name(role: role))
        names[role] = colour
        return colour
    }

    /// Of a line or another mark without words that somebody gave the colour `chosen`.
    func mark(_ chosen: FfiRgb) -> Color {
        if let known = marks[chosen] { return known }
        let colour = Color(dark: dark.mark(chosen: chosen), light: light.mark(chosen: chosen))
        marks[chosen] = colour
        return colour
    }
}

/// Two are the same only if nothing was chosen between them.
extension LookColours: Equatable {
    static func == (one: LookColours, other: LookColours) -> Bool { one === other }
}
