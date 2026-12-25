//! What the person chose for this iPhone: one value for every account, never sent to a server. What
//! follows an account is its server's, and what the shared SDK keeps for a device stays with it.

public import Foundation
public import Observation

/// Every property starts with what the app does for somebody who never opened its settings, and is
/// stored as soon as it changes.
@MainActor
@Observable
public final class DeviceSettings {
    /// Whether the messages that a jump to the newest skipped are kept in mind and led back to.
    public var showsHourglass: Bool { didSet { keep(showsHourglass, as: .showsHourglass) } }
    public var appearance: Appearance { didSet { keep(appearance.stored, as: .appearance) } }
    public var messages: MessageLook { didSet { keep(messages.stored, as: .messages) } }
    /// How many steps larger than the iPhone's own text Papo's is, or smaller when negative.
    public var textSizeSteps: Int { didSet { keep(textSizeSteps, as: .textSizeSteps) } }
    public static let mostTextSizeSteps = 3

    /// The names under which the choices are stored. They stay as they are once a version is out.
    private enum Key: String {
        case showsHourglass = "settings.showsHourglass"
        case appearance = "settings.appearance"
        case messages = "settings.messages"
        case textSizeSteps = "settings.textSizeSteps"
    }

    @ObservationIgnored private let store: UserDefaults

    public init(store: UserDefaults = .standard) {
        self.store = store
        showsHourglass = store.choice(Key.showsHourglass.rawValue) ?? true
        appearance = Appearance(stored: store.choice(Key.appearance.rawValue) ?? [:])
        messages = MessageLook(stored: store.choice(Key.messages.rawValue) ?? [:])
        let most = Self.mostTextSizeSteps
        textSizeSteps = min(max(store.choice(Key.textSizeSteps.rawValue) ?? 0, -most), most)
    }

    private func keep(_ value: Any, as key: Key) {
        store.set(value, forKey: key.rawValue)
    }
}

extension UserDefaults {
    /// Nil when nothing was chosen, or when what is stored is something else.
    fileprivate func choice<Value>(_ key: String) -> Value? { object(forKey: key) as? Value }
}
