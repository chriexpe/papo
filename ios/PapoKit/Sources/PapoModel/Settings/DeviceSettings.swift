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
    /// Whether pictures, sounds and films go without their metadata, and under a random name, unless
    /// the person decides otherwise for one of them. It counts for a file when it is attached.
    public var anonymizesAttachments: Bool {
        didSet { keep(anonymizesAttachments, as: .anonymizesAttachments) }
    }

    /// The names under which the choices are stored. They stay as they are once a version is out.
    private enum Key: String {
        case showsHourglass = "settings.showsHourglass"
        case anonymizesAttachments = "settings.anonymizesAttachments"
    }

    @ObservationIgnored private let store: UserDefaults

    public init(store: UserDefaults = .standard) {
        self.store = store
        showsHourglass = store.choice(Key.showsHourglass.rawValue) ?? true
        anonymizesAttachments = store.choice(Key.anonymizesAttachments.rawValue) ?? false
    }

    private func keep(_ value: Any, as key: Key) {
        store.set(value, forKey: key.rawValue)
    }
}

extension UserDefaults {
    /// Nil when nothing was chosen, or when what is stored is something else.
    fileprivate func choice<Value>(_ key: String) -> Value? { object(forKey: key) as? Value }
}
