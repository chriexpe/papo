//! Moving something in a list without dragging it, as VoiceOver and menus offer it.

/// One place up or down.
public enum ListStep: CaseIterable, Sendable {
    case up
    case down
}
