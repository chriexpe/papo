//! What a person chose about how Papo looks on this iPhone, and how that is stored. The colours that
//! follow from it are the SDK's to find.

public import PapoFFI

public struct Appearance: Equatable, Sendable {
    /// Nil follows the iPhone: `byDay` while it is light and `byNight` while it is dark.
    public var theme: FfiTheme?
    public var byDay = FfiTheme.light
    public var byNight = FfiTheme.graphite
    public var accent = FfiAccent.blue
    public var background = defaultBackground()
    public var highlightHues = defaultHighlightHues()

    public init() {}

    /// The theme for what is drawn dark, or light. A chosen one makes the app all dark or all light, but a
    /// page that is always dark, such as one about a picture, still needs a dark theme.
    public func theme(inTheDark: Bool) -> FfiTheme {
        if let theme, theme.isDark == inTheDark { return theme }
        return inTheDark ? byNight : byDay
    }

    /// What the SDK finds the colours for.
    public func choice(inTheDark: Bool) -> FfiLookChoice {
        FfiLookChoice(
            theme: theme(inTheDark: inTheDark), accent: accent, background: background,
            highlightHues: highlightHues)
    }
}

extension FfiTheme {
    public static let darkOnes: [FfiTheme] = [.graphite, .oled]
    public static let lightOnes: [FfiTheme] = [.light, .softLight]

    public var isDark: Bool { Self.darkOnes.contains(self) }
}

// MARK: - Stored

extension Appearance {
    /// As a property list. The names in it stay as they are once a version is out.
    var stored: [String: Any] {
        var stored: [String: Any] = [
            "byDay": byDay.storedName, "byNight": byNight.storedName,
            "accent": accent.storedName,
            "background": background.colours.map { [Double($0.hueDegrees), Double($0.vividness)] },
            "strength": Double(background.strength),
            "mentionHue": Double(highlightHues.mentionDegrees),
            "everyoneHue": Double(highlightHues.everyoneDegrees),
            "replyHue": Double(highlightHues.replyDegrees),
        ]
        stored["theme"] = theme?.storedName
        return stored
    }

    /// What is missing or is something else keeps its default.
    init(stored: [String: Any]) {
        func number(_ name: String) -> Float? { (stored[name] as? Double).map(Float.init) }
        theme = FfiTheme(storedName: stored["theme"])
        byDay = FfiTheme(storedName: stored["byDay"]).flatMap { $0.isDark ? nil : $0 } ?? byDay
        byNight =
            FfiTheme(storedName: stored["byNight"]).flatMap { $0.isDark ? $0 : nil } ?? byNight
        accent = FfiAccent(storedName: stored["accent"]) ?? accent
        if let colours = stored["background"] as? [[Double]] {
            background.colours = colours.filter { $0.count == 2 }.map {
                FfiBackgroundColour(hueDegrees: Float($0[0]), vividness: Float($0[1]))
            }
        }
        background.strength = number("strength") ?? background.strength
        highlightHues.mentionDegrees = number("mentionHue") ?? highlightHues.mentionDegrees
        highlightHues.everyoneDegrees = number("everyoneHue") ?? highlightHues.everyoneDegrees
        highlightHues.replyDegrees = number("replyHue") ?? highlightHues.replyDegrees
    }
}

/// A choice that is stored by a name of its own, whatever its place among the others.
private protocol StoredByName: Equatable {
    static var all: [Self] { get }
    var storedName: String { get }
}

extension StoredByName {
    fileprivate init?(storedName: Any?) {
        guard let name = storedName as? String,
            let value = Self.all.first(where: { $0.storedName == name })
        else { return nil }
        self = value
    }
}

extension FfiTheme: StoredByName {
    fileprivate static let all = darkOnes + lightOnes

    fileprivate var storedName: String {
        switch self {
        case .oled: "oled"
        case .graphite: "graphite"
        case .light: "light"
        case .softLight: "softLight"
        }
    }
}

extension FfiAccent: StoredByName {
    /// In the settings' order.
    public static let all: [FfiAccent] = [.blue, .indigo, .teal, .green, .pink, .orange]

    fileprivate var storedName: String {
        switch self {
        case .blue: "blue"
        case .indigo: "indigo"
        case .teal: "teal"
        case .green: "green"
        case .pink: "pink"
        case .orange: "orange"
        }
    }
}
