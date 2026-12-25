//! What the person chose is still chosen when the app starts again, and what was not has its default.

import Foundation
import PapoModel
import Testing

@MainActor struct DeviceSettingsTests {
    private let name = "DeviceSettingsTests." + UUID().uuidString

    @Test func startsWithTheDefaults() throws {
        try withStore { store in
            #expect(DeviceSettings(store: store).showsHourglass)
            #expect(!DeviceSettings(store: store).anonymizesAttachments)
        }
    }

    @Test func aChoiceOutlivesTheApp() throws {
        try withStore { store in
            DeviceSettings(store: store).showsHourglass = false
            #expect(!DeviceSettings(store: store).showsHourglass)
            DeviceSettings(store: store).anonymizesAttachments = true
            #expect(DeviceSettings(store: store).anonymizesAttachments)
        }
    }

    @Test func somethingElseUnderTheNameIsNoChoice() throws {
        try withStore { store in
            store.set("no", forKey: "settings.showsHourglass")
            #expect(DeviceSettings(store: store).showsHourglass)
        }
    }

    private func withStore(_ body: (UserDefaults) throws -> Void) throws {
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        try body(store)
    }
}
