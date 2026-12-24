//! Papo's Graphite and Light colours, as far as the demo shows them.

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
    static let papoSpeaking = Color(dark: 0x3FBF68, light: 0x008F3B)
    static let papoAway = Color(dark: 0xE7AC2A, light: 0xA97100)
    static let papoLeave = Color(dark: 0xD02D31, light: 0xD02D31)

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

/// A rounded square with a picture, as Papo draws people and servers. The name beside it, or the
/// button around it, says who that is.
struct Picture: View {
    let symbol: String
    let colour: Color
    let size: CGFloat
    var presence: Presence?
    var talking = false

    private var markSize: CGFloat { size * 0.36 }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            .fill(colour.gradient)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.5))
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
            }
            .frame(width: size, height: size)
            // A hole around the mark, so that it stands clear of the picture on any background.
            .overlay(alignment: .bottomTrailing) {
                if presence != nil {
                    Circle()
                        .frame(width: markSize, height: markSize)
                        .offset(x: 3, y: 3)
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
            .overlay(alignment: .bottomTrailing) {
                if let presence {
                    PresenceMark(presence: presence, size: markSize - 4)
                        .offset(x: 1, y: 1)
                }
            }
            .overlay {
                if talking {
                    RoundedRectangle(cornerRadius: size * 0.32 + 3, style: .continuous)
                        .strokeBorder(Color.papoSpeaking, lineWidth: 2)
                        .padding(-4)
                }
            }
    }
}

/// Each presence has its own shape, not only its own colour.
private struct PresenceMark: View {
    let presence: Presence
    let size: CGFloat

    var body: some View {
        mark
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var mark: some View {
        switch presence {
        case .available: Circle().fill(Color.papoSpeaking)
        case .away: symbol("moon.fill", .papoAway)
        case .busy: symbol("minus.circle.fill", .papoLeave)
        case .offline: Circle().strokeBorder(Color.papoMuted, lineWidth: size * 0.26)
        }
    }

    private func symbol(_ name: String, _ colour: Color) -> some View {
        Image(systemName: name).resizable().scaledToFit().foregroundStyle(colour)
    }
}

extension Picture {
    init(_ person: Person, size: CGFloat, presence: Presence? = nil, talking: Bool = false) {
        self.init(
            symbol: person.symbol, colour: person.colour, size: size, presence: presence,
            talking: talking)
    }

    init(_ server: Server, size: CGFloat) {
        self.init(symbol: server.symbol, colour: server.colour, size: size)
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    /// A menu's or a list's row with one of Papo's icons.
    init(
        _ title: LocalizedStringKey, image: String, role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(role: role, action: action) { SwiftUI.Label(title, image: image) }
    }
}

/// One of Papo's icons as a button with a full-size touch target.
struct IconButton: View {
    let icon: String
    let label: LocalizedStringKey
    let action: () -> Void

    init(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void = {}) {
        self.icon = icon
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(icon)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
