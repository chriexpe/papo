//! The room of a panel over the composer. The panel takes the keyboard's place: as the keyboard goes,
//! the composer sinks and the panel fills what it leaves, so that the messages above stay where they
//! are. All lengths are points.

public import Foundation

public struct PanelRoom: Equatable, Sendable {
    public enum Panel: Sendable {
        case closed
        /// As high as the keyboard.
        case low
        /// Over the messages.
        case tall
    }

    /// Between two pieces of glass.
    public static let gap: CGFloat = 12
    /// How far a keyboard lifts the composer until one was seen. The low panel is 300 high then.
    public static let assumedKeyboard: CGFloat = 312

    private let panel: Panel
    /// How far the keyboard lifts the composer now.
    private let keyboard: CGFloat
    /// How far it does when a message is written with it.
    private let usualKeyboard: CGFloat

    /// The keyboard is `forMessage` when it types into the composer, and not into the panel. It takes
    /// the place of the panel then.
    public init(
        _ panel: Panel, keyboard: CGFloat, usualKeyboard: CGFloat, forMessage: Bool
    ) {
        self.panel = forMessage && keyboard > 0 ? .closed : panel
        self.keyboard = keyboard
        self.usualKeyboard = usualKeyboard
    }

    /// Whether a length is that of a whole keyboard. A hardware keyboard shows only a bar.
    public static func isKeyboard(_ height: CGFloat) -> Bool { height >= 200 }

    /// What is kept free above the composer, with half a gap on both sides of the panel in it.
    public var reserved: CGFloat {
        panel == .closed ? 0 : max(0, usualKeyboard - keyboard)
    }

    /// Of a low panel once the keyboard is gone.
    public var lowHeight: CGFloat { usualKeyboard - Self.gap }

    /// Of the panel, which reaches over the messages when that is more than `reserved`. `free` is the
    /// height of the page above the composer.
    public func height(free: CGFloat) -> CGFloat {
        let low = max(0, reserved - Self.gap)
        return panel == .tall ? max(low, free * 0.88 - Self.gap) : low
    }
}
